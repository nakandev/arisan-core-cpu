# CPU Study

## RV32M division

`DIV`, `DIVU`, `REM`, and `REMU` use a shared restoring divider that
processes 8 bits per cycle. Each instruction occupies EX for four cycles
without bus waits; external stalls extend that time. Interrupts arriving
during an active division are taken after the instruction completes.

The CPU's `pipeline_hold` output pauses instruction fetch while the divider is
busy. Integrations must preserve any outstanding fetch response and avoid
issuing new fetches until it is deasserted, as the AHB bridge does.

Run the directed cycle, stall, reset, and interrupt test with
`make -C test test-divider`. Timing at 30 MHz depends on FPGA synthesis and
place-and-route; it is not guaranteed by the four-cycle division alone.
