# Architecture Reference

Everything you need to re-orient after time away from the project: the pipeline shape, what
every file is for, the signal naming convention, and how each hazard mechanism works.

---

## 1. Pipeline overview

A classic 5-stage in-order pipeline. Every instruction traverses all five stages in order,
one stage per cycle, with a pipeline buffer (a bank of flip-flops) between each pair.

```mermaid
flowchart LR
    IF["<b>IF</b><br/>Instruction Fetch<br/><i>PC, instruction memory</i>"]
    ID["<b>ID</b><br/>Decode<br/><i>decoder, regfile read,<br/>immediate gen</i>"]
    EX["<b>EX</b><br/>Execute<br/><i>forward muxes, ALU,<br/>comparator,<br/>jump/branch resolution</i>"]
    MEM["<b>MEM</b><br/>Memory<br/><i>load/store unit</i>"]
    WB["<b>WB</b><br/>Write Back<br/><i>result mux, regfile write</i>"]

    IF -->|IF/ID| ID -->|ID/EX| EX -->|EX/MEM| MEM -->|MEM/WB| WB
    WB -.->|write port| ID
    EX -.->|jump target + flush| IF
    ID -.->|stall| IF
```

**Key structural facts:**

- The register file is **written on the rising clock edge and read combinationally**. It is
  **write-through** — a read in the same cycle as a write returns the *new* value, so no stall
  is needed for that case (§5.2).
- Jumps and branches resolve in **EX**, so a taken one must squash the 2 instructions already fetched
  behind it (§5.3).
- Both memories are byte-addressed and store instruction/data words **little-endian**,
  matching the RISC-V default: `RAM[n]` holds bits `[7:0]`, `RAM[n+3]` holds bits `[31:24]`.
  (The course scaffold was big-endian; it was flipped before Tier 5 so that sub-word loads
  and any future `riscv-tests` / Spike comparison work against the real convention.)

---

## 2. File reference

### Top level

| File | What it does | Why it's needed |
|---|---|---|
| **`Core.sv`** | Top-level module. Declares every inter-stage wire and instantiates all five stages plus the two hazard controllers and both memories. Contains no logic of its own. | The single place where the datapath is wired together. When you add an instruction that needs a new signal routed between stages, this is where the wire is declared and connected. |

### Stage modules

| File | What it does | Why it's needed |
|---|---|---|
| **`IF_Stage.sv`** | Computes `Next_PC` (priority: `reset` → `flush_en` → `stall` → predicted target or `PC + 4`) and holds the **IF/ID pipeline buffer**. Instantiates `Fetch`, `Instr_Mem` and `Branch_Predictor`. | Owns PC selection — every control-flow change (jump, flush, stall) ultimately lands here. |
| **`ID_Stage.sv`** | The instruction decoder: maps opcode/`funct3`/`funct7` to an ALU operation, operand-select muxes, write-back mux, and LSU control. Generates immediates, reads the register file, and holds the **ID/EX pipeline buffer**. Instantiates `Register_File` and `Stall_Control`. | The largest and most-edited file. **Adding a new instruction almost always means adding a case here.** |
| **`EX_Stage.sv`** | Holds the two **forwarding muxes** (FA for operand A, FB for operand B), works out the real target (the ALU result with bit 0 cleared for `JAL`/`JALR`, a dedicated `PC + offset` adder for branches), sends the result back to train the predictor, and holds the **EX/MEM pipeline buffer**. Instantiates `ALU`, `Divider`, `Comparator` and `Flush_Control`. | Where hazard *resolution* physically happens — the forward muxes select between the register-read value and a bypassed result. |
| **`Mem_Stage.sv`** | The Load/Store Unit. Gates memory access on `lsu_en & alu_valid & mem_gnt`, selects/extends loaded data, and holds the **MEM/WB pipeline buffer**. | Where load sizing and sign/zero-extension live. It is the **only** place signedness is decided: `DRAM` returns sub-words right-aligned with zeros above, and this stage sign-extends `LB`/`LH` while passing `LBU`/`LHU` through unchanged. Also enforces alignment. |
| **`WB_Stage.sv`** | Pure combinational mux choosing what gets written to the register file: ALU result, memory result, an immediate (`LUI`), or `PC+4` (`JAL`, `JALR`). Drives `writeback_data` and its valid bit. | The single point where a result becomes architectural state. Its output is also the MEM/WB forwarding source. |

### Hazard control

| File | What it does | Why it's needed |
|---|---|---|
| **`FWD_Control.sv`** | Compares the source registers of the instruction in EX against the destination registers in EX/MEM and MEM/WB. Emits `FA`/`FB` mux select codes. EX/MEM is checked first so the **newest** value wins. | Eliminates most RAW data hazards without stalling. Purely combinational. |
| **`Stall_Control.sv`** | Raises `stall_op` for **load-use** hazards — a load in EX whose destination is a source of the instruction in ID. | Covers the one case forwarding *cannot* fix. Lives inside `ID_Stage`. |
| **`Flush_Control.sv`** | Decides whether the instruction in EX really jumped (`taken_op`), and asserts `flush_en` when IF guessed its direction or target wrong. | Squashes the 2 wrong-path instructions in IF and ID. A correct guess flushes nothing. Instantiated inside `EX_Stage`. |

### Functional units

| File | What it does | Why it's needed |
|---|---|---|
| **`ALU.sv`** | Combinational arithmetic/logic: add, sub, set-less-than (signed/unsigned), AND/OR/XOR, the three shifts, and the four multiplies (one shared 33 × 33 signed multiplier). Emits `alu_result` and `alu_valid`. | The compute core. New ALU operations get a `case` arm here. Also computes memory addresses and jump targets. |
| **`Comparator.sv`** | Combinational branch comparison: six functions selected by `comparator_func_code`, whose values equal B-type `funct3`. Outputs `result` (taken) and `valid`; both are 0 when disabled or for a reserved `funct3`. | Lets a branch compare `rs1` and `rs2` while a separate adder computes its target. Fed by the **post-forwarding** operand muxes. |
| **`Divider.sv`** | `DIV`, `DIVU`, `REM`, `REMU`: a restoring divider that works out one quotient bit per cycle, 34 cycles in all (§5.5). | A divide is far too slow for one cycle. Instantiated in `EX_Stage`. |
| **`Branch_Predictor.sv`** | Guesses, from the PC alone, whether the instruction in IF will jump and where to (§5.4). Combinational lookup, trained by EX at the clock edge. | Without it every jump and taken branch costs 2 cycles. Instantiated in `IF_Stage`. |
| **`Register_File.sv`** | 32 × 32-bit architectural registers, built from `DFlipFlop` instances with a one-hot write-enable decoder. Two combinational read ports with write-through (§5.2), one clocked write port. `x0` is hardwired to zero (its flip-flop has `enable` tied low). | Architectural state. Note the **single write port** — this is why writeback must stay in-order, one instruction per cycle. |
| **`DFlipFlop.sv`** | Parameterized `DATA_WIDTH` D flip-flop with synchronous reset and an enable. | Primitive building block for the register file. |
| **`Fetch.sv`** | The PC register itself, plus the instruction-memory request signals. | Separates "hold the PC" from "decide the next PC" (which `IF_Stage` does). |

### Memories

| File | What it does | Why it's needed |
|---|---|---|
| **`Instr_Mem.sv`** | 1 KB byte-addressed instruction memory, read synchronously, assembled little-endian into a 32-bit word. | Holds the test program. The testbench fills `instr_RAM` through its `write_instr(addr, word)` task. |
| **`DRAM.sv`** | 1 KB byte-addressed data memory, combinational read, little-endian. Implements all five loads (`LB`/`LBU` share an arm, as do `LH`/`LHU` — same address, same bytes). Clocked, byte-enabled write port for `SB`/`SH`/`SW`; misaligned stores are suppressed. | Backing store for load/store instructions. |

### Shared definitions

| File | What it does | Why it's needed |
|---|---|---|
| **`include/core_pkg.sv`** | `package CORE_PKG` — RISC-V opcode parameters (`OPCODE_OP`, `OPCODE_LOAD`, …) and every control enum: `alu_opcode_e`, `operand_a_mux`, `operand_b_mux`, `load_store_func_code`, `write_back_mux_selector`, `pc_mux`, `comparator_func_code`, `forward_mux_code`. | Single source of truth for control encodings, imported by every module. Several enum values are pre-scaffolded for instructions not yet implemented. |

### Verification and build

| File | What it does | Why it's needed |
|---|---|---|
| **`testbench/core_tb.sv`** | Drives clock and reset, loads a test program into `instr_RAM` byte by byte, then checks final register values against expected results via the `check_reg` task. Programs
are loaded one 32-bit word at a time through the `write_instr` task (`write_data` for data
memory), which is the single place byte order is expressed on the test side. Prints PASS/FAIL per register and an overall verdict. Dumps `Core_Simulation.vcd`. | The primary regression test. **Self-checking** — it fails loudly rather than requiring waveform inspection. |
| **`tests/riscv/`** | Runs the official `riscv-tests` rv32ui and rv32um programs. `run.py` builds each one, `riscv_test.h` replaces the CSR/`ECALL` environment, `link.ld` places it at address 0, and `riscv_tb.sv` loads it into both memories and watches for the result store. | Independent of our own tests, so it can catch a misreading of the spec. |
| **`tests/cpi/`** | Measures CPI. `cpi_tb.sv` counts instructions at EX and tags each bubble with its cause; `cpi.py` builds and runs the `.s` programs; the `cal_*` ones have hand-counted cycles. | Shows where cycles are lost, and gives a before/after number for each performance change. |
| **`Makefile`** | `make sim` builds and runs; `make submit` builds the course tarball; `make clean` removes artifacts. | Convenience. Note: requires GNU `make`, which is not always present on Windows — the raw `iverilog` command in the README always works. |
| **`ModelSim/compile.do`, `ModelSim/init.do`** | Tcl scripts for compiling and launching the design under ModelSim/Questa. | Alternative simulator, useful for its waveform viewer. |
| **`vcdtrace.py`** | Parses a VCD and prints final register values, a stall/flush timeline, and every register write with its timestamp. | Written to diff our waveform against course-provided golden reference VCDs. Invaluable for signal-level debugging. |
| **`vcdsig.py`** | Parses a VCD and prints a change timeline for a chosen set of signals (`stall`, `flush_en`, `FA`, `FB`). | Narrower companion to `vcdtrace.py`, for isolating control-signal timing bugs. |

---

## 3. The signal naming convention ("decoder ring")

This trips everyone up, including the person who wrote it. The rule:

> **A signal's prefix names the pipeline buffer it is the output of — which is one stage
> *behind* where the instruction currently is.**

So `id_write_addr_reg_op` is the output of the **ID/EX buffer**, meaning it is the
destination register of the instruction that has now advanced into **EX**.

| Signal | Output of buffer | Destination register of the instruction now in… |
|---|---|---|
| `id_write_addr_reg_op` | ID/EX | **EX** |
| `ex_write_addr_reg_op` | EX/MEM | **MEM** |
| `lsu_write_addr_reg_op` | MEM/WB | **WB** |

Suffix conventions: `_ip` = input port, `_op` = output port, `_pt` = pass-through (a value
being carried down the pipeline for a later stage rather than used here).

---

## 4. Adding a new instruction — the checklist

Work through these ten questions. For a simple R-type ALU op, only #2 and #3 need work.

| # | Question | File |
|---|---|---|
| 1 | Does the operation exist as an enum value? | `include/core_pkg.sv` |
| 2 | Does the ALU compute it? | `ALU.sv` |
| 3 | Does decode recognize the opcode/funct bits? | `ID_Stage.sv` |
| 4 | Where do the operands come from? | `ID_Stage.sv` (`operand_a_select` / `operand_b_select`) |
| 5 | Where does the result go? | `ID_Stage.sv` (`writeback_mux`), `WB_Stage.sv` |
| 6 | Does it need a new immediate format? | `ID_Stage.sv` (immediate generation) |
| 7 | Does it access memory? | `Mem_Stage.sv`, `DRAM.sv` |
| 8 | Does it change control flow? | `Flush_Control.sv`, `IF_Stage.sv`, `EX_Stage.sv` |
| 9 | Does forwarding handle it? | `FWD_Control.sv` |
| 10 | Does stalling handle it? | `Stall_Control.sv` |

Instructions sharing an existing opcode (e.g. any new `OPCODE_OP` ALU op) inherit rows 4–10
for free — that's why the R-type family was cheap to complete.

---

## 5. How each hazard mechanism works

### 5.1 Data forwarding

`FWD_Control` compares the EX-stage instruction's source registers against the destinations
sitting in the EX/MEM and MEM/WB buffers, and drives two mux selects:

| Code | Meaning | Data source in `EX_Stage` |
|---|---|---|
| `ORIGINAL_SELECT` (0) | no hazard | the register-file read value |
| `EX_RESULT_SELECT` (1) | forward from EX/MEM | the local registered `alu_result_op` |
| `WB_RESULT_SELECT` (3) | forward from MEM/WB | `fw_wb_data` (the write-back data) |
| `MEM_DATA_EX_SELECT` (4) | forward from EX/MEM **to the store data** | `alu_result_op`, into `mem_wdata` |
| `MEM_DATA_WB_SELECT` (5) | forward from MEM/WB **to the store data** | `fw_wb_data`, into `mem_wdata` |

EX/MEM is tested **before** MEM/WB so the newest value wins when a register was written
twice in flight. Comparisons use `===`/`!==` because decode signals can be high-Z.

The last two codes exist because **a store's `rs2` does not go to the ALU.** Operand B
carries the S-type immediate, so emitting `EX_RESULT_SELECT` on `fb_mux` for a store would
replace the offset and compute `rs1 + forwarded_data`. The `MEM_DATA_*` codes match no arm in
the operand-B mux — they fall through its `default`, the immediate survives, and a third mux
on `mem_wdata` picks them up instead. One select line, two consumers, disambiguated by the
encoding.

### 5.1a MEM→MEM store-data forwarding

A store needs its data in **MEM**, one stage later than an ALU op needs its operands. That
one stage of slack is why a load feeding a store costs **no bubble at all**:

```
lw  x5, 0(x1)     IF  ID  EX  MEM  WB
sw  x5, 0(x6)         IF  ID  EX   MEM     <- needs data in the same cycle the load is in WB
```

The EX-stage mux cannot reach this, because the store passes through EX one cycle *before*
the loaded word exists — `alu_result_op` for a load holds the effective **address**. So a
second mux lives in `Mem_Stage`, selecting between the buffered `mem_wdata_pt_ip` and
`fw_wb_data_ip`, driven by a one-bit `mem_wdata_mux_op` that `FWD_Control` computes as a
continuous `assign` *outside* its opcode `case` — that block asks what the instruction in EX
needs, while this asks about a different instruction in a different stage.

Two consequences worth knowing:

- **The MEM mux is downstream, so when both fire it wins.** For an ALU producer at distance 1
  both forward identical values; for a load producer they differ and the MEM mux silently
  corrects the EX mux. No suppression logic was needed. It also fixes producers whose
  write-back source is not the ALU (`READ_PC4`, `READ_REGFILE`), where `EX_RESULT_SELECT` was
  always wrong.
- **No priority logic is needed** on the MEM comparison. When a store is in MEM, everything in
  MEM/WB is older than it — MEM/WB holds exactly the instruction immediately before, so there
  is only one candidate.

This required one new pipeline register: `rs2`'s *address* through the EX/MEM buffer, since
`FWD_Control` otherwise only knows the `rs2` of the instruction in EX. The *opcode* needed
none — `ex_lsu_en` and `ex_lsu_operator` are already EX/MEM outputs.

### 5.2 Register file write-through

A register takes its new value at the clock edge that ends the cycle. An instruction in ID that
reads a register WB is writing *this same cycle* would get the old value. That is the distance-3
case, too old for the forwarding muxes in EX.

Each read port in `Register_File` covers it by returning the write port's data directly when:

1. the write enable is high,
2. the write address equals the read address, and
3. the register is not `x0`, which must always read as zero even when an instruction names it
   as its destination (`jalr x0, 0(ra)`).

If a newer producer is also in EX or MEM, the value read here is out of date, but it does not
matter: the forwarding muxes replace it once the instruction reaches EX.

`Stall_Control` used to stall for this case. Its `src1_used` / `src2_used` logic is left over from
that and no longer affects `stall_op`.

### 5.2a Stores stall asymmetrically

A store is the only instruction whose two source operands have different hazard requirements,
because they are consumed in different stages:

| operand | holds | consumed in | needs a bubble when a load produces it? |
|---|---|---|---|
| `rs1` | base address | **EX** | **yes** — forwarding cannot reach a load result that early |
| `rs2` | data to store | **MEM** | **no** — §5.1a covers it |

So `OPCODE_STORE`'s arm in `Stall_Control` makes the same load-use test as `OPCODE_OPIMM`: `rs1`
only.

### 5.2b Loads and branches

- **Loads** read only `rs1`, in EX, so they share the `OPCODE_OPIMM` arm. Without it, `lw`
  feeding the next `lw`'s base (`p = p->next`) uses the first load's address.
- **`JALR`** also reads only `rs1`, in EX, and shares the same arm. `JAL` reads no registers.
- **Branches** read both registers in EX, so they need exactly the R-type stalls and forwards.

### 5.3 Flush

Jumps and branches resolve in EX. By then, two more instructions have been fetched into IF and
ID, along the path IF guessed (§5.4). If the guess was wrong, `Flush_Control` asserts `flush_en`,
which:

- forces `Next_PC` to `next_PC_addr_op` from `EX_Stage`,
- clears the IF/ID buffer, and
- turns the ID/EX buffer contents into a bubble.

`Flush_Control` first works out whether the instruction really jumped, as `taken_op`:

| `pc_mux` | target | jumped when |
|---|---|---|
| `ALU_RESULT` (`JAL`, `JALR`) | ALU: `PC + J_IMM` or `rs1 + I_IMM`, bit 0 cleared | `alu_valid` — always taken |
| `BRANCH_RESULT` | adder: `PC + B_IMM` | comparator `valid && result` — only if taken |

`pc_mux` is set in ID and only says what kind of instruction it is. For a branch the decision
does not exist until the comparator runs in EX, which is why the second condition is needed.

It then compares that with the guess, and flushes on either kind of mistake:

| guess | really | flush | next PC |
|---|---|---|---|
| not taken | not taken | no | – |
| not taken | taken | yes | the real target |
| taken | not taken | yes | **this instruction's** `PC + 4` |
| taken | taken, same target | no | – |
| taken | taken, different target | yes | the real target |

Cost: **2 cycles per wrong guess**, nothing for a right one.

### 5.4 Branch prediction

`Branch_Predictor` is a gshare predictor. It has two tables and an 8-bit history register, `ghr`,
holding the results of the last 8 branches, newest in bit 0:

| Table | Size | Index | Holds |
|---|---|---|---|
| BTB | 64 entries | `pc[7:2]` | valid, is-branch, 24-bit tag `pc[31:8]`, target |
| BHT | 256 × 2-bit counters | `pc[9:2] ^ ghr` | 0, 1 = predict not taken; 2, 3 = predict taken |

**Lookup, in IF, for every PC.** The instruction is not decoded yet, so a BTB hit is what says it
is a branch or jump. It is predicted taken on a hit, if it is a jump or its counter is 2 or 3.

**The guess travels with its instruction** through the IF/ID and ID/EX buffers, because EX checks it
two cycles later, when IF is already guessing about something else. It is held on a stall and
cleared for an empty slot.

**The BHT row travels with the guess too.** `ghr` has usually changed by the time a branch reaches
EX, so working the row out again could train a different counter from the one that guessed. EX
returns the row it was given (`pred_bht_idx` down, `update_bht_idx` back).

**Training, from EX.** A branch shifts its result into `ghr` and moves its counter one step towards what really happened, stopping
at 0 and 3. Counters start at 2, "weakly taken". Any instruction that jumped is written to the BTB. Jumps use neither a counter nor the history.

The predictor can only cost cycles, never correctness, because EX checks every guess. That also
means a broken one can pass every value check, so testbench phase 8 counts flushes too.

### 5.5 Multiply and divide

**Multiply** takes one cycle in the ALU, so forwarding and stalls treat it like an `ADD`. Each
operand gets a 33rd bit: a copy of bit 31 if the instruction treats it as signed, otherwise 0. One
signed multiplier then covers all four instructions, and each picks a half of the product.

**Divide** takes 34 cycles in EX: one to save the operands, 32 steps, and one with the result ready.
`EX_Stage` raises `div_busy` for the first 33:

| Where | While `div_busy` is 1 |
|---|---|
| IF | holds the PC and the IF/ID buffer, the same as for a load-use stall |
| ID/EX buffer | **keeps the divide**. A load-use stall would replace it with a bubble |
| EX/MEM buffer | receives empty slots, so the instructions ahead finish normally |

- **The operands are saved in the first cycle.** Forwarded values come from MEM and WB, and those
  instructions leave while the divide waits.
- **Signs are removed first and put back at the end**, so the steps only see positive numbers. The
  remainder takes the sign of the dividend.
- **Division by zero and overflow need almost no logic.** A divisor of 0 always "fits", which gives a
  quotient of all 1s and the dividend as remainder, as RISC-V requires. The only guard is not to
  negate that quotient.
- **A divide is never flushed**, because only an instruction in EX can cause a flush.

---

## 6. Known limitations

- **The instruction at address 0 is skipped after reset.** No fetch is requested during reset, and the
  PC moves to 4 as soon as it ends. Every program must start with a `NOP`. To be fixed with the
  move to block RAM (roadmap step 2).
- **A jump or branch target that is not 4-byte aligned** fetches a misaligned word instead of
  raising an exception.
- **Returns are often mispredicted.** The BTB remembers one target per instruction, so a function
  called from several places usually returns to a different one. A return address stack would
  fix this. CPI is 1.177 (`tests/cpi/`).
- **MEM→MEM forwarding lengthens the critical path.** The chain `MEM/WB buffer → WB_Stage mux
  → writeback_data → Mem_Stage mux → DRAM.wdata_ip` all settles within one cycle. It buys a
  bubble on every `lw`/`sw` pair, which is the right trade in simulation; it is worth
  measuring once Vivado is in the loop.
- **Misaligned accesses are silent** rather than raising a trap, since there are no
  exceptions. A misaligned **load** yields `32'hz` from `Mem_Stage`; a misaligned **store**
  performs no write at all. The asymmetry is deliberate: a check must sit no later than the
  commit point, and for a store that is the memory array itself, so the guard lives in
  `DRAM` rather than in the LSU.
- **Latent defects in the memory path**, deferred to the synthesis cleanup: `DRAM`'s
  `default` arm assigns a 32-bit literal to a 24-bit target and leaves `[7:0]` unassigned;
  `load_data_op` is unassigned when `data_req_ip` is low; `Mem_Stage`'s outer `case` has no
  `default`, so an unmatched operator silently holds the previous load's value; and that
  block uses blocking assignments inside a clocked process.
- **No exception, CSR, or privileged-mode support.** Deliberately out of scope for now.
- **Memory is a fixed 1-cycle model** — no cache, no miss path, no variable latency.
