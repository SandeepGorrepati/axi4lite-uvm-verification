//==============================================================================
// axi4lite_monitor.sv
// UVM monitor: observes completed AXI4-Lite transactions on the bus and
// broadcasts reconstructed transactions through an analysis port.
//==============================================================================
class axi4lite_monitor extends uvm_monitor;
    `uvm_component_utils(axi4lite_monitor)

    virtual axi4lite_if vif;
    uvm_analysis_port #(axi4lite_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("MON", "virtual interface not set for monitor")
    endfunction

    task run_phase(uvm_phase phase);
        axi4lite_seq_item wr, rd;
        bit got_aw = 0, got_w = 0, write_reported = 0;
        forever begin
            @(vif.mon_cb);
            if (!vif.mon_cb.aresetn) begin
                wr = null;
                rd = null;
                got_aw = 0;
                got_w = 0;
                write_reported = 0;
                continue;
            end

            // With this DUT, memory commits when BVALID rises, even if
            // the master never handshakes B before reset.
            if (wr != null && got_aw && got_w && vif.mon_cb.bvalid) begin
                if (!write_reported) begin
                    wr.resp = vif.mon_cb.bresp;
                    ap.write(wr);
                    write_reported = 1;
                end
                if (vif.mon_cb.bready) begin
                    wr = null;
                    got_aw = 0;
                    got_w = 0;
                    write_reported = 0;
                end
            end
            if (rd != null && vif.mon_cb.rvalid && vif.mon_cb.rready) begin
                rd.data = vif.mon_cb.rdata;
                rd.resp = vif.mon_cb.rresp;
                ap.write(rd);
                rd = null;
            end

            if (vif.mon_cb.awvalid && vif.mon_cb.awready) begin
                if (wr == null) wr = axi4lite_seq_item::type_id::create("mon_wr");
                wr.dir = axi4lite_seq_item::AXI_WRITE;
                wr.addr = vif.mon_cb.awaddr;
                got_aw = 1;
            end
            if (vif.mon_cb.wvalid && vif.mon_cb.wready) begin
                if (wr == null) wr = axi4lite_seq_item::type_id::create("mon_wr");
                wr.data = vif.mon_cb.wdata;
                wr.strb = vif.mon_cb.wstrb;
                got_w = 1;
            end
            if (vif.mon_cb.arvalid && vif.mon_cb.arready) begin
                rd = axi4lite_seq_item::type_id::create("mon_rd");
                rd.dir = axi4lite_seq_item::AXI_READ;
                rd.addr = vif.mon_cb.araddr;
            end
        end
    endtask
endclass
