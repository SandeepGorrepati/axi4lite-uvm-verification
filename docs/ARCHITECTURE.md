# AXI4-Lite UVM — Architecture

```text
                         +---------------------- axi4lite_env ----------------------+
                         |                                                          |
  sequences  --------->  sequencer --> driver --> [ AXI4-Lite interface ] --> DUT   |
  (write_read,           |                              |   (axi4lite_slave: 256x32 |
   random, directed,     |                              |    mem, byte strobes,     |
   error/DECERR)         |                           monitor                        |
                         |                              | (analysis port)           |
                         |                +-------------+-------------+              |
                         |                v                           v              |
                         |        scoreboard                     coverage            |
                         |   (reference model:                (covergroups:          |
                         |    data + response                  op, addr incl. oob,    |
                         |    prediction)                      strobe, resp, cross)   |
                         |                                                          |
                         |   RAL: uvm_reg_block + uvm_mem + adapter (axi4lite_ral)   |
                         +----------------------------------------------------------+

   Bound SVA (in axi4lite_if): handshake stability ($stable), no-X on payload,
   legal response (OKAY/DECERR), bounded write/read completion.

   Injectable bugs:  +define+INJECT_WSTRB_BUG  (data -> scoreboard catches)
                     +define+INJECT_BRESP_ERR  (protocol -> SVA catches)
```

## Component roles
- **sequencer/driver** — arbitrate and drive AXI4-Lite handshakes from transactions.
- **monitor** — publish writes at first sampled BVALID and reads on R handshake; discard partial captures on reset.
- **scoreboard** — predicted-memory reference model; checks read data **and** the
  response code (OKAY in-range / DECERR out-of-range).
- **coverage** — functional coverage model (see `COVERAGE_PLAN.md`).
- **RAL** — register/memory abstraction (`regmodel.mem.write/read`).
- **SVA** — protocol legality, bound in the interface.

## Mid-transaction reset

The driver checks sampled reset while waiting on each request, programmable delay and response. It idles bus outputs and calls item_done once even if reset aborts the item. The sequence sees reset_aborted; RAL maps it to UVM_NOT_OK. A queued item waits for reset release before it drives the bus.

The monitor discards partial AW/W/AR state on sampled reset. A write with sampled BVALID already committed in this DUT, so the scoreboard retains the update even if reset prevents its B handshake. The scoreboard preserves memory across reset. The directed test schedules falling-edge reset after observing the selected phase at a clock edge. A reset between an internal commit and its first sampled BVALID is outside that test's model contract.
