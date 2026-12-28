# Project instructions

A 5-stage pipelined RV32IM processor in SystemVerilog with dynamic branch prediction, extended
from a 6-instruction course subset. The next goal is an SoC on a ZedBoard.

**Read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) before making changes.** It documents
every file, the pipeline structure, the signal naming convention, and the hazard mechanisms.
[`docs/ROADMAP.md`](docs/ROADMAP.md) has the remaining work in priority order, and
[`docs/ENGINEERING_LOG.md`](docs/ENGINEERING_LOG.md) has the history of bugs and decisions.

---

## How to work with me on this project

This is a learning project. I am an undergraduate building this to understand computer
architecture and to defend every line of it in interviews.

- **Do not write or edit the `.sv` design files.** Point me at the exact file and line, tell
  me what the problem is and why, and let me write the RTL myself. Then review what I wrote.
- **The one exception is `testbench/core_tb.sv`**, which you may edit — but ask first.
- Explain the *reasoning*, not just the fix. If I have a misconception, correct the
  misconception rather than just handing me working code.
- Instruction encodings come from the **RISC-V ISA specification**, never guessed and never
  inferred from the internal `alu_opcode_e` enum values (those are arbitrary internal tags,
  unrelated to machine encoding).

---

## Build and run

No GNU `make` on the Windows dev machine — run the commands directly (Git Bash):

```bash
iverilog -g2012 -I include -s Core_tb -o core_tb \
  ./include/core_pkg.sv ./testbench/core_tb.sv \
  Core.sv Fetch.sv Instr_Mem.sv IF_Stage.sv ID_Stage.sv Stall_Control.sv \
  ALU.sv EX_Stage.sv FWD_Control.sv DRAM.sv DFlipFlop.sv Register_File.sv \
  Mem_Stage.sv WB_Stage.sv Flush_Control.sv Comparator.sv Branch_Predictor.sv \
  Divider.sv
vvp core_tb
```

The testbench is self-checking: it prints PASS/FAIL per register and `ALL TESTS PASSED` or a
failure count. Two harmless iverilog warnings are expected (`constant selects in always_*`
and `Case unique/unique0 qualities are ignored`).

Also run the official programs after any RTL change: `python tests/riscv/run.py` (setup in the
README). They and `core_tb` catch different bugs, so both must pass.

`vcdtrace.py` and `vcdsig.py` parse `Core_Simulation.vcd` for signal-level debugging.

---

## Conventions that will trip you up

- **Start every program with a NOP.** The instruction at address 0 is never executed after reset
  (ARCHITECTURE §6).
- **Signal prefixes name the pipeline buffer a signal exits, not the stage the instruction is
  in.** `id_write_addr_reg_op` is the ID/EX buffer output — the destination register of the
  instruction now in **EX**. Full table in `ARCHITECTURE.md §3`.
- Suffixes: `_ip` = input port, `_op` = output port, `_pt` = pass-through.
- Instruction and data memories are **byte-addressed, little-endian** (the RISC-V default):
  `RAM[n]` holds bits `[7:0]`, `RAM[n+3]` holds bits `[31:24]`. The testbench loads programs
  with the `write_instr(addr, word)` task — pass the 32-bit word, never individual bytes.
  Byte order appears in exactly three places: `Instr_Mem.sv`, `DRAM.sv`, and those tasks.
- `===` / `!==` are used deliberately, because decode signals can be high-Z. (These are
  simulation-only operators and will need replacing before synthesis.)
- `$signed()` is required wherever an operation is signed — the operands are declared
  `logic [31:0]` (unsigned), so `>>>` alone does *not* produce an arithmetic shift.

---

## Testing philosophy

Value-based testing is **not sufficient** for a pipeline. Two real bugs in this project
survived value testing entirely — the forwarded data was correct, but the mux-select
encodings and stall timing were wrong. They were only found by diffing VCD waveforms against
reference traces signal by signal.

When adding a test, pick operands that make a **wrong** implementation fail:

- `SRL` vs `SRA` must be tested on a **negative** value, or they produce identical results.
- `SLT` vs `SLTU` must be tested on operands where signed and unsigned disagree.
- `ADDI` with a large negative immediate guards the I-type decode (bit 30 is an immediate
  bit there, not a funct7 bit).

---

## Working across two machines

The repo is the single source of truth — chat history and Claude's memory files are local to
each machine and do not sync. `git pull` when starting, `commit` + `push` before switching.

Do **not** keep the working copy inside a OneDrive-synced folder; OneDrive and git will
corrupt each other's state.
