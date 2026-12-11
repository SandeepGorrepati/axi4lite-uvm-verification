//==============================================================================
// axi4lite_test.sv
// Test library. Base test builds the env; derived tests pick a sequence.
//==============================================================================
class axi4lite_base_test extends uvm_test;
    `uvm_component_utils(axi4lite_base_test)

    axi4lite_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = axi4lite_env::type_id::create("env", this);
    endfunction

    // Drop objection after the chosen sequence finishes (overridden below)
    virtual task run_phase(uvm_phase phase); endtask
endclass

//------------------------------------------------------------------------------
// Smoke / sanity: directed write-read pairs.
//------------------------------------------------------------------------------
class axi4lite_sanity_test extends axi4lite_base_test;
    `uvm_component_utils(axi4lite_sanity_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_phase(uvm_phase phase);
        axi4lite_write_read_seq seq = axi4lite_write_read_seq::type_id::create("seq");
        phase.raise_objection(this);
        assert(seq.randomize() with { num_pairs == 10; });
        seq.start(env.agent.sqr);
        phase.phase_done.set_drain_time(this, 100ns);
        phase.drop_objection(this);
    endtask
endclass

//------------------------------------------------------------------------------
// Regression: directed corner cases + constrained-random traffic + readbacks,
// to push functional coverage up. This is the default test.
//------------------------------------------------------------------------------
class axi4lite_regression_test extends axi4lite_base_test;
    `uvm_component_utils(axi4lite_regression_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_phase(uvm_phase phase);
        axi4lite_timing_seq timing_seq=axi4lite_timing_seq::type_id::create("timing_seq");
        axi4lite_init_seq init_seq = axi4lite_init_seq::type_id::create("init_seq");
        axi4lite_directed_seq   d_seq   = axi4lite_directed_seq::type_id::create("d_seq");
        axi4lite_write_read_seq wr_seq  = axi4lite_write_read_seq::type_id::create("wr_seq");
        axi4lite_random_seq     rnd_seq = axi4lite_random_seq::type_id::create("rnd_seq");
        axi4lite_error_seq      err_seq = axi4lite_error_seq::type_id::create("err_seq");

        phase.raise_objection(this);
        init_seq.start(env.agent.sqr);
        d_seq.start(env.agent.sqr);
        timing_seq.start(env.agent.sqr);
        assert(wr_seq.randomize() with { num_pairs == 16; });
        wr_seq.start(env.agent.sqr);
        assert(rnd_seq.randomize() with { num_txns == 40; });
        rnd_seq.start(env.agent.sqr);
        assert(err_seq.randomize() with {num_txns == 12;});
        err_seq.start(env.agent.sqr);          // out-of-range -> DECERR error path
        phase.phase_done.set_drain_time(this, 200ns);
        phase.drop_objection(this);
    endtask
endclass

//------------------------------------------------------------------------------
// RAL test: access the slave memory through the register-abstraction layer
// (regmodel.mem.write/read) instead of hand-driving addresses.
// Run with +UVM_TESTNAME=axi4lite_ral_test
//------------------------------------------------------------------------------
class axi4lite_ral_test extends axi4lite_base_test;
    `uvm_component_utils(axi4lite_ral_test)

    axi4lite_reg_block   regmodel;
    axi4lite_reg_adapter adapter;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);                 // builds env (agent/scoreboard/cov)
        regmodel = axi4lite_reg_block::type_id::create("regmodel");
        regmodel.build();                          // configures uvm_mem + locks model
    endfunction

    function void connect_phase(uvm_phase phase);
        adapter = axi4lite_reg_adapter::type_id::create("adapter");
        regmodel.default_map.set_sequencer(env.agent.sqr, adapter);
    endfunction

    task run_phase(uvm_phase phase);
        uvm_status_e   status;
        uvm_reg_data_t rdata;
        phase.raise_objection(this);
        for (int i = 0; i < 8; i++) begin
            regmodel.mem.write(status, i, 32'hA000_0000 + i, .parent(null));
            if(status != UVM_IS_OK) `uvm_fatal("RAL", "write status failure")
            regmodel.mem.read (status, i, rdata,            .parent(null));
            if(status != UVM_IS_OK) `uvm_fatal("RAL", "read status failure")
            if (rdata !== (32'hA000_0000 + i))
                `uvm_error("RAL", $sformatf("mem[%0d] expected 0x%08h got 0x%08h",
                           i, 32'hA000_0000 + i, rdata))
            else
                `uvm_info("RAL", $sformatf("mem[%0d] OK = 0x%08h", i, rdata), UVM_LOW)
        end
        phase.phase_done.set_drain_time(this, 200ns);
        phase.drop_objection(this);
    endtask
endclass


class axi4lite_reset_seq extends uvm_sequence #(axi4lite_seq_item);
    `uvm_object_utils(axi4lite_reset_seq)
    typedef enum {RUN, CANCEL_AW, CANCEL_W, CANCEL_B, CANCEL_R} reset_point;
    virtual axi4lite_if vif;

    function new(string name = "axi4lite_reset_seq");
        super.new(name);
    endfunction

    task access_word(bit write_op, bit [31:0] data, reset_point point = RUN);
        axi4lite_seq_item tr = axi4lite_seq_item::type_id::create("reset_item");
        start_item(tr);
        tr.dir = write_op ? axi4lite_seq_item::AXI_WRITE : axi4lite_seq_item::AXI_READ;
        tr.addr = 'h24;
        tr.data = data;
        tr.strb = '1;
        tr.aw_delay = point == CANCEL_W ? 6 : 0;
        tr.w_delay = point == CANCEL_AW ? 6 : 0;
        tr.b_delay = point == CANCEL_B ? 6 : 0;
        tr.r_delay = point == CANCEL_R ? 6 : 0;
        fork
            finish_item(tr);
            begin
                if (point != RUN) begin
                    do @(vif.mon_cb); while (!(
                        (point == CANCEL_AW && vif.mon_cb.awvalid && vif.mon_cb.awready) ||
                        (point == CANCEL_W && vif.mon_cb.wvalid && vif.mon_cb.wready) ||
                        (point == CANCEL_B && vif.mon_cb.bvalid && !vif.mon_cb.bready) ||
                        (point == CANCEL_R && vif.mon_cb.rvalid && !vif.mon_cb.rready)));
                    vif.reset_request = 1;
                    wait (!vif.reset_request);
                    `uvm_info("RESET", $sformatf("Exercised %s", point.name()), UVM_LOW)
                end
            end
        join
        if (tr.reset_aborted != (point != RUN))
            `uvm_fatal("RESET", $sformatf("Unexpected abort status at %s", point.name()))
        if (point == RUN && (tr.resp != 0 || (!write_op && tr.data !== data)))
            `uvm_fatal("RESET", $sformatf("Post-reset response=%b data=%h expected=%h", tr.resp, tr.data, data))
    endtask

    task body();
        access_word(1, 'h12345678);
        access_word(1, 'hbad00001, CANCEL_AW);
        access_word(0, 'h12345678);
        access_word(1, 'hbad00002, CANCEL_W);
        access_word(0, 'h12345678);
        access_word(1, 'h98765432, CANCEL_B);
        access_word(0, 'h98765432, CANCEL_R);
        access_word(0, 'h98765432);
        access_word(1, 'h55aaff00);
        access_word(0, 'h55aaff00);
    endtask
endclass

class axi4lite_reset_test extends axi4lite_base_test;
    `uvm_component_utils(axi4lite_reset_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_phase(uvm_phase phase);
        axi4lite_reset_seq seq = axi4lite_reset_seq::type_id::create("reset_seq");
        phase.raise_objection(this);
        seq.vif = env.agent.mon.vif;
        seq.start(env.agent.sqr);
        phase.drop_objection(this);
    endtask
endclass
