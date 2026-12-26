`timescale 1ns/1ps
// Free Icarus test of the real DUT; this is separate from the UVM environment.
module tb_protocol;
  reg aclk=0, aresetn=0;
  always #5 aclk=~aclk;
  reg [31:0] awaddr=0,wdata=0,araddr=0;
  reg [3:0] wstrb=0;
  reg awvalid=0,wvalid=0,bready=0,arvalid=0,rready=0;
  wire awready,wready,bvalid,arready,rvalid;
  wire [1:0] bresp,rresp;
  wire [31:0] rdata;
  axi4lite_slave dut(.*);
  task automatic send_aw(input [31:0] a,input integer delay_cycles);
    repeat(delay_cycles) @(negedge aclk);
    @(negedge aclk); awaddr=a; awvalid=1;
    do @(posedge aclk); while(!awready);
    @(negedge aclk); awvalid=0;
  endtask
  task automatic send_w(input [31:0] d,input [3:0] s,input integer delay_cycles);
    repeat(delay_cycles) @(negedge aclk);
    @(negedge aclk); wdata=d; wstrb=s; wvalid=1;
    do @(posedge aclk); while(!wready);
    @(negedge aclk); wvalid=0;
  endtask
  task automatic write_word(input [31:0] a,d,input [3:0] s,input integer ad,wd,bh,input [1:0] exp);
    fork send_aw(a,ad); send_w(d,s,wd); join
    wait(bvalid); @(negedge aclk);
    repeat(bh) begin
      if(bvalid !== 1 || bresp !== exp) $fatal(1,"B response/stability addr=%h",a);
      @(negedge aclk);
    end
    if(bvalid !== 1 || bresp !== exp) $fatal(1,"B response addr=%h",a);
    bready=1; @(negedge aclk); bready=0;
  endtask
  task automatic read_word(input [31:0] a,exp,input integer rh,input [1:0] er);
    @(negedge aclk); araddr=a; arvalid=1;
    do @(posedge aclk); while(!arready);
    @(negedge aclk); arvalid=0;
    wait(rvalid); @(negedge aclk);
    repeat(rh) begin
      if(rvalid !== 1 || rresp !== er || rdata !== exp)
        $fatal(1,"R response/stability addr=%h got=%h expected=%h",a,rdata,exp);
      @(negedge aclk);
    end
    if(rvalid !== 1 || rresp !== er || rdata !== exp)
      $fatal(1,"R response addr=%h got=%h expected=%h",a,rdata,exp);
    rready=1; @(negedge aclk); rready=0;
  endtask
  // DUT-specific: the slave samples memory when it raises ARREADY.
  // A simultaneous nonblocking write therefore returns the pre-write word.
  integer collisions=0, dual_stalls=0;
  always @(posedge aclk) if (aresetn) begin
    if (dut.do_write && arvalid && !arready && !rvalid &&
        araddr == dut.awaddr_q) collisions <= collisions + 1;
    if (bvalid && !bready && rvalid && !rready) dual_stalls <= dual_stalls + 1;
  end

  task automatic overlap_matrix;
    integer profile, mask, lane, skew_a, skew_w, stalls_before;
    reg [31:0] merged;
    begin
      write_word(4,32'hcafef00d,15,0,0,0,0);
      for (profile=0; profile<3; profile=profile+1) begin
        skew_a = (profile==2) ? 2 : 0;
        skew_w = (profile==1) ? 2 : 0;
        for (mask=0; mask<16; mask=mask+1) begin
          write_word(0,32'h11223344,15,0,0,0,0);
          merged = 32'h11223344;
          for (lane=0; lane<4; lane=lane+1)
            if (mask[lane]) merged[8*lane +: 8] = 8'hff ^ merged[8*lane +: 8];
          stalls_before = dual_stalls;
          fork
            write_word(0,32'heeddccbb,mask[3:0],skew_a,skew_w,6,0);
            begin
              // Commit is two edges after the later channel first asserts VALID.
              repeat(2+skew_a+skew_w) @(negedge aclk);
              read_word(0,32'h11223344,3,0);
            end
          join
          if (dual_stalls <= stalls_before) $fatal(1,"missing concurrent stalls");
          read_word(0,merged,0,0);
          // An independent read must progress even while B is stalled.
          fork
            write_word(0,merged,15,skew_a,skew_w,10,0);
            begin
              wait(bvalid === 1'b1);
              read_word(4,32'hcafef00d,1,0);
              if (bvalid !== 1 || bready !== 0) $fatal(1,"read missed stalled B");
            end
          join
        end
      end
      if (collisions != 48) $fatal(1,"expected 48 collisions, got %0d",collisions);
      $display("PASS: %0d same-word collisions, 48 independent reads under B stall, %0d dual-stall cycles",collisions,dual_stalls);
    end
  endtask
  integer f,rc,n=0,ad,wd,bh,rh,br,rr;
  reg [31:0] a,d,s,ra,exp;
  initial begin
    repeat(3) @(negedge aclk); aresetn=1;
    f=$fopen("build/vectors.txt","r");
    if(!f) $fatal(1,"missing oracle vectors");
    while(!$feof(f)) begin
      rc=$fscanf(f,"%h %h %h %h %h %h %h %h %h %h %h\n",a,d,s,ad,wd,bh,rh,ra,exp,br,rr);
      if(rc != 11) $fatal(1,"malformed vector %0d",n);
      write_word(a,d,s[3:0],ad,wd,bh,br[1:0]);
      read_word(ra,exp,rh,rr[1:0]); n=n+1;
    end
    $fclose(f);
    overlap_matrix();
    // Reset cancels a partial write; no orphan response may appear.
    send_aw(0,0);
    aresetn=0; repeat(3) @(negedge aclk); aresetn=1;
    repeat(8) begin @(negedge aclk); if(bvalid || rvalid) $fatal(1,"orphan response after reset"); end
    write_word(0,32'h12345678,15,0,0,4,0);
    read_word(0,32'h12345678,4,0);
    $display("PASS: %0d oracle write/read pairs; AW/W skew, 16 strobes, backpressure, DECERR, alias protection, reset",n);
    $finish;
  end
  initial begin #2000000; $fatal(1,"protocol regression watchdog"); end
endmodule
