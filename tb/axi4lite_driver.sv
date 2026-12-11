//==============================================================================
// axi4lite_driver.sv
// UVM driver: converts transactions into AXI4-Lite pin wiggles.
//==============================================================================
class axi4lite_driver extends uvm_driver #(axi4lite_seq_item);
    `uvm_component_utils(axi4lite_driver)

    virtual axi4lite_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("DRV", "virtual interface not set for driver")
    endfunction

    task run_phase(uvm_phase phase);
        @(vif.drv_cb);
        reset_signals();
        forever begin
            axi4lite_seq_item tr;
            seq_item_port.get_next_item(tr);
            do @(vif.drv_cb); while (!vif.drv_cb.aresetn);
            tr.reset_aborted = 1;
            if (tr.dir == axi4lite_seq_item::AXI_WRITE) drive_write(tr);
            else                                        drive_read(tr);
            reset_signals();
            seq_item_port.item_done();
        end
    endtask

    task reset_signals();
        vif.drv_cb.awvalid <= 1'b0;
        vif.drv_cb.wvalid  <= 1'b0;
        vif.drv_cb.bready  <= 1'b0;
        vif.drv_cb.arvalid <= 1'b0;
        vif.drv_cb.rready  <= 1'b0;
        vif.drv_cb.awaddr  <= '0;
        vif.drv_cb.wdata   <= '0;
        vif.drv_cb.wstrb   <= '0;
        vif.drv_cb.araddr  <= '0;
    endtask

    // Sample reset on every cycle, including programmable channel delays.
    task drive_write(axi4lite_seq_item tr);
        bit aw_pending = 0, w_pending = 0;
        bit aw_done = 0, w_done = 0;
        for (int unsigned cycle = 0; ; cycle++) begin
            if (aw_pending && vif.drv_cb.awready) begin
                aw_pending = 0;
                aw_done = 1;
                vif.drv_cb.awvalid <= 0;
            end
            if (w_pending && vif.drv_cb.wready) begin
                w_pending = 0;
                w_done = 1;
                vif.drv_cb.wvalid <= 0;
            end
            if (aw_done && w_done) break;
            if (cycle == tr.aw_delay) begin
                aw_pending = 1;
                vif.drv_cb.awaddr <= tr.addr;
                vif.drv_cb.awvalid <= 1;
            end
            if (cycle == tr.w_delay) begin
                w_pending = 1;
                vif.drv_cb.wdata <= tr.data;
                vif.drv_cb.wstrb <= tr.strb;
                vif.drv_cb.wvalid <= 1;
            end
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end

        do begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end while (!vif.drv_cb.bvalid);
        repeat (tr.b_delay) begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end
        vif.drv_cb.bready <= 1;
        do begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end while (!vif.drv_cb.bvalid);
        tr.resp = vif.drv_cb.bresp;
        tr.reset_aborted = 0;
    endtask

    task drive_read(axi4lite_seq_item tr);
        vif.drv_cb.araddr <= tr.addr;
        vif.drv_cb.arvalid <= 1;
        do begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end while (!vif.drv_cb.arready);
        vif.drv_cb.arvalid <= 0;

        do begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end while (!vif.drv_cb.rvalid);
        repeat (tr.r_delay) begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end
        vif.drv_cb.rready <= 1;
        do begin
            @(vif.drv_cb);
            if (!vif.drv_cb.aresetn) return;
        end while (!vif.drv_cb.rvalid);
        tr.data = vif.drv_cb.rdata;
        tr.resp = vif.drv_cb.rresp;
        tr.reset_aborted = 0;
    endtask
endclass
