# Functional coverage scope

Observed on Verilator 5.052 + UVM 2020.3.1, seed 20261022: sanity 72.22%, regression 100.00%, RAL 38.89%. See REGRESSION_SUMMARY.md for the recorded run.

`cg_axi` samples writes on the first observed BVALID and reads on a completed R handshake. Coverpoints distinguish read/write, four address regions (low/mid/high/out-of-bounds), grouped write-strobe classes, and OKAY/DECERR. The operation/address cross has eight combinations. Strobe single-bit patterns are grouped into one declared bin; default bins must not be interpreted as an exhaustive mask coverage metric. The separate directed timing sequence and protocol test exercise all 16 masks explicitly.

Initialization writes every word. Directed timed reads span low/mid/high, and error traffic spans both operations out-of-bounds. This makes targeted bin closure reproducible rather than relying on chance.

100% applies only to the declared covergroup and tool calculation. It does not establish all bit/data combinations, code coverage closure, arbitrary concurrent outstanding traffic, reset recovery inside UVM, or four-state correctness. Those are not represented by this percentage.

## Coverage and acceptance plan

| Requirement | Stimulus | Evidence |
|---|---|---|
| Read/write × low/mid/high/out of range | Directed boundary traffic, initialization, seeded random and DECERR sequence | Eight declared operation/address cross bins |
| Byte masks × AW/W arrival | Timing sequence and independent protocol oracle | All 16 masks and simultaneous, AW-first, W-first directed cases |
| Response stalls | B/R ready delays in timing and random sequences | B/R persistence and payload stability SVA |
| Mid-transaction reset | Reset after sampled AW-only, W-only, stalled B and stalled R | Four explicit test markers and data checks per reset run |
| Response origin | Force RVALID before an AR handshake | Required unsolicited-response assertion diagnostic |
| Checker sensitivity | Mutate ignored WSTRB and illegal BRESP | Nonzero oracle-run exits with matching diagnostics |

Reset markers and negative checks are separate from the declared covergroup percentage. The current monitor and stimulus operate on serialized transactions. Future coverage work includes four-state knownness, more reset phase alignments, arbitrary outstanding traffic, and portable commercial-tool runs.
