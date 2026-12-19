# 5-Stage Pipelined RISC-V Processor

A synthesizable-style SystemVerilog implementation of a classic 5-stage pipelined RISC-V
processor, with full hazard handling: data forwarding, load-use stalling, write-back
stalling, and control-flow flushing.

The core began as a course assignment (Georgia Tech ECE 3058, Lab 2 — a 6-instruction
subset) and is being extended into a complete RV32I implementation, then RV32IM with
dynamic branch prediction.

---

## Current status

**30 of ~37 RV32I instructions implemented.** Every ALU instruction in the base ISA is
complete — both register-register and register-immediate forms — as are the full load and
store families. Verified in simulation by a 43-check self-checking testbench.

Note one gap: the store **datapath** is complete and verified, but store **hazard handling**
is not. Forwarding and stall logic dispatch on opcode and have no `OPCODE_STORE` arm, so a
store whose source register was produced within the previous three instructions reads a
stale value. See [ROADMAP.md](docs/ROADMAP.md) Tier 6.

| Group | Instructions | Status |
|---|---|---|
| R-type (register–register) | `ADD` `SUB` `SLT` `SLTU` `AND` `OR` `XOR` `SLL` `SRL` `SRA` | ✅ complete, verified |
| I-type ALU | `ADDI` `SLTI` `SLTIU` `XORI` `ORI` `ANDI` `SLLI` `SRLI` `SRAI` | ✅ complete, verified |
| Loads | `LW` `LB` `LH` `LBU` `LHU` | ✅ complete, verified |
| Stores | `SB` `SH` `SW` | 🟡 datapath verified; hazard logic missing |
| Branches | — | ⬜ not started |
| Jumps | `JAL` | 🟡 1 of 2 |
| Upper-immediate | `LUI` `AUIPC` | ✅ complete, verified |

Hazard handling is complete and verified for the implemented subset:

- **Data forwarding** — EX/MEM and MEM/WB bypass into the EX stage, with EX/MEM priority
- **Load-use stall** — 1-cycle bubble when a load result is needed by the next instruction
- **Write-back stall** — resolves the read/write conflict in the non-write-through register file
- **Flush** — squashes 2 wrong-path instructions when a jump resolves in EX

See [`docs/ROADMAP.md`](docs/ROADMAP.md) for what's left and in what order.

---

## Quick start

Requires [Icarus Verilog](https://steveicarus.github.io/iverilog/) (`iverilog` + `vvp`) on
your `PATH`. GTKWave is optional, for waveform viewing.

**Build and run the testbench:**

```bash
iverilog -g2012 -I include -s Core_tb -o core_tb \
  ./include/core_pkg.sv ./testbench/core_tb.sv \
  Core.sv Fetch.sv Instr_Mem.sv IF_Stage.sv ID_Stage.sv Stall_Control.sv \
  ALU.sv EX_Stage.sv FWD_Control.sv DRAM.sv DFlipFlop.sv Register_File.sv \
  Mem_Stage.sv WB_Stage.sv Flush_Control.sv
vvp core_tb
```

If GNU `make` is available, `make sim` does the same thing.

**Expected output** — the testbench is self-checking:

```
=========== R-TYPE ALU TEST RESULTS ===========
  PASS  x5  AND   = 0x00000008
  ...
ALL TESTS PASSED
```

**View waveforms:**

```bash
gtkwave Core_Simulation.vcd
```

---

## Repository layout

```
.
├── Core.sv                 top level — instantiates and wires all five stages
├── IF_Stage.sv             fetch stage + next-PC mux + IF/ID buffer
├── ID_Stage.sv             decode stage + register file + ID/EX buffer
├── EX_Stage.sv             execute stage + forwarding muxes + EX/MEM buffer
├── Mem_Stage.sv            memory stage (LSU) + MEM/WB buffer
├── WB_Stage.sv             write-back result mux
├── ...                     supporting units (see docs/ARCHITECTURE.md)
├── include/core_pkg.sv     shared package: opcodes, enums, control encodings
├── testbench/core_tb.sv    self-checking testbench
├── ModelSim/               ModelSim/Questa scripts (alternative simulator)
└── docs/
    ├── ARCHITECTURE.md     what every file does and why it exists
    ├── ROADMAP.md          remaining instructions, grouped by difficulty
    └── ENGINEERING_LOG.md  dated record of changes, bugs, and decisions
```

---

## Documentation

- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** — file-by-file reference, the pipeline
  diagram, the signal naming convention, and how each hazard mechanism works.
  **Start here** if you're returning to the project after a break.
- **[docs/ROADMAP.md](docs/ROADMAP.md)** — the remaining RV32I instructions in tiers, plus
  the longer-term M-extension and branch-prediction phases.
- **[docs/ENGINEERING_LOG.md](docs/ENGINEERING_LOG.md)** — running log of what changed,
  what broke, and why decisions were made.

---

## Credits

The scaffold, module skeletons, and course-provided infrastructure are from Georgia Tech
ECE 3058 (original author: Ivan Zou). The hazard-handling logic (forwarding, stalling,
flushing) and all instruction-set extensions beyond the original 6-instruction subset are
my own work.
