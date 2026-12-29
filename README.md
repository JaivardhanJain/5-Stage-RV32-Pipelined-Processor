# 5-Stage Pipelined RISC-V Processor

A synthesizable-style SystemVerilog implementation of a classic 5-stage pipelined RISC-V
processor, with full hazard handling: data forwarding, register file write-through,
load-use stalling, and control-flow flushing.

The core began as a course assignment (Georgia Tech ECE 3058, Lab 2 — a 6-instruction
subset) and has been extended into an RV32IM core with dynamic branch prediction.

---

## Current status

**All 37 RV32I computational, memory and control-flow instructions and all 8 M-extension
instructions are implemented**, datapath and hazard handling alike. `FENCE` executes as a NOP; `ECALL` and `EBREAK` are deliberately
deferred. Verified in simulation two ways:

- a **294-check self-checking testbench** aimed at this pipeline's hazards
- the official **[riscv-tests](https://github.com/riscv-software-src/riscv-tests) rv32ui
  and rv32um programs: 49 of 49 run pass** (41 + 8), using a custom environment header in place of the CSR and
  `ECALL` setup. Two are skipped: `fence_i` and `ma_data` (misaligned accesses)

The separate `riscv-arch-test` compliance suite has not been run.

**CPI: 1.177** on five small hand-written benchmarks, 30% fewer cycles than the 1.686 baseline:

| Change | CPI |
|---|---|
| Baseline | 1.686 |
| Register file write-through | 1.564 |
| 2-bit branch predictor + BTB | 1.216 |
| gshare | **1.177** |

The method and full breakdown are in the [engineering log](docs/ENGINEERING_LOG.md).

The end goal is an RV32IM SoC on a ZedBoard with a systolic array. See
[ROADMAP.md](docs/ROADMAP.md) for the build order.

| Group | Instructions | Status |
|---|---|---|
| R-type (register–register) | `ADD` `SUB` `SLT` `SLTU` `AND` `OR` `XOR` `SLL` `SRL` `SRA` | ✅ complete, verified |
| I-type ALU | `ADDI` `SLTI` `SLTIU` `XORI` `ORI` `ANDI` `SLLI` `SRLI` `SRAI` | ✅ complete, verified |
| Loads | `LW` `LB` `LH` `LBU` `LHU` | ✅ complete, verified |
| Stores | `SB` `SH` `SW` | ✅ complete, verified |
| Branches | `BEQ` `BNE` `BLT` `BGE` `BLTU` `BGEU` | ✅ complete, verified |
| Jumps | `JAL` `JALR` | ✅ complete, verified |
| Upper-immediate | `LUI` `AUIPC` | ✅ complete, verified |
| Multiply | `MUL` `MULH` `MULHSU` `MULHU` | ✅ complete, verified |
| Divide | `DIV` `DIVU` `REM` `REMU` | ✅ complete, verified |

Hazard handling covers every implemented instruction:

- **Data forwarding** — EX/MEM and MEM/WB bypass into the EX stage, with EX/MEM priority
- **MEM→MEM store-data forwarding** — a store needs its data in MEM, one stage later than an
  ALU op needs its operands, so a load feeding a store forwards from WB into MEM with **no
  bubble at all**. This mux sits downstream of the EX-stage one, so when both fire it wins —
  which is what corrects a load producer, whose EX-stage forward supplied the effective
  address instead of the loaded word
- **Load-use stall** — 1-cycle bubble when a load result is needed by the next instruction.
  For stores this applies to the **base address only**; the store data is covered by the
  MEM→MEM path above
- **Register file write-through** — a register read in the same cycle it is written returns the
  new value, so a result needed three instructions later costs nothing. `x0` is excluded and
  always reads as zero
- **Branch prediction** — a gshare predictor (256 two-bit counters, 8 bits of branch history)
  and a 64-entry branch target buffer guess the next PC in IF, for branches and jumps alike.
  A correct guess costs nothing
- **Divide stall** — a divide spends 34 cycles in EX. IF, ID and EX hold while the instructions
  ahead of it finish
- **Flush** — EX checks every guess, and squashes 2 wrong-path instructions when the direction
  or the target was wrong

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
  Mem_Stage.sv WB_Stage.sv Flush_Control.sv Comparator.sv Branch_Predictor.sv \
  Divider.sv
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

**Run the official riscv-tests:**

Needs Python 3, a host `gcc` (used only as a preprocessor) and the
`riscv64-unknown-elf` binutils. Set `RISCV_BIN` to their folder if they are not in
`C:/msys64/ucrt64/bin`.

```bash
git clone --depth 1 https://github.com/riscv-software-src/riscv-tests.git third_party/riscv-tests
python tests/riscv/run.py              # everything
python tests/riscv/run.py add jalr     # only some
```

**Measure CPI:**

Needs Python 3 and the same binutils, but not the riscv-tests download.

```bash
python tests/cpi/cpi.py                # everything
python tests/cpi/cpi.py fib sieve      # only some
```

It prints each program's CPI and the cycles lost to each kind of stall and flush.

**View waveforms:**

```bash
gtkwave Core_Simulation.vcd
```

---

## Repository layout

```
.
├── Core.sv                 the processor — wires all five stages, with ports for both memories
├── IF_Stage.sv             fetch stage + next-PC mux + IF/ID buffer
├── ID_Stage.sv             decode stage + register file + ID/EX buffer
├── EX_Stage.sv             execute stage + forwarding muxes + EX/MEM buffer
├── Comparator.sv           branch comparison unit (instantiated in EX)
├── Divider.sv              multi-cycle divider (instantiated in EX)
├── Branch_Predictor.sv     gshare predictor + branch target buffer (instantiated in IF)
├── Mem_Stage.sv            memory stage (LSU) + MEM/WB buffer
├── WB_Stage.sv             write-back result mux
├── ...                     supporting units (see docs/ARCHITECTURE.md)
├── include/core_pkg.sv     shared package: opcodes, enums, control encodings
├── testbench/core_tb.sv    self-checking testbench
├── tests/riscv/            harness for the official riscv-tests
├── tests/cpi/              CPI measurement and benchmarks
├── ModelSim/               ModelSim/Questa scripts (alternative simulator)
└── docs/
    ├── ARCHITECTURE.md     what every file does and why it exists
    ├── ROADMAP.md          build order for the SoC, and what is finished
    └── ENGINEERING_LOG.md  dated record of changes, bugs, and decisions
```

---

## Documentation

- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** — file-by-file reference, the pipeline
  diagram, the signal naming convention, and how each hazard mechanism works.
  **Start here** if you're returning to the project after a break.
- **[docs/ROADMAP.md](docs/ROADMAP.md)** — the plan from here to the finished SoC, and
  how the instruction set was built up in tiers.
- **[docs/ENGINEERING_LOG.md](docs/ENGINEERING_LOG.md)** — running log of what changed,
  what broke, and why decisions were made.

---

## Credits

The scaffold, module skeletons, and course-provided infrastructure are from Georgia Tech
ECE 3058 (original author: Ivan Zou). The hazard-handling logic (forwarding, stalling,
flushing) and all instruction-set extensions beyond the original 6-instruction subset are
my own work.
