# Engineering Log

Reverse-chronological record of what changed, what broke, and why decisions were made.

**Format:** one entry per working session. Record the *reasoning*, not just the diff — git
already has the diff. Bugs are worth more words than features.

---

## 2026-08-19 — Tier 3: I-type ALU instructions (RV32I ALU set complete)

**Added** 8 instructions, one file touched (`ID_Stage.sv`): `SLTI` `SLTIU` `XORI` `ORI`
`ANDI` `SLLI` `SRLI` `SRAI`.

`ALU.sv` needed **zero** changes — every operation already existed from Tiers 1–2. The
immediate forms compute the same functions as their register-register twins, and each shares
its twin's `funct3`, so the work was purely decode.

**Immediate generation also needed zero changes.** The I-type immediate is built as
`$signed(instr[31:20])`, and the ALU shift cases already mask to `[4:0]` — which selects
exactly `instr[24:20]`, the `shamt` field. This holds for `SRAI` too, where
`instr[31:25] = 0100000` sets a bit high in the immediate field without disturbing the low
five. Verified by reasoning first, then confirmed in simulation.

**The bit-30 split.** `SRLI` and `SRAI` share `funct3 = 101` and are distinguished by
instruction bit 30 — the same "alternate operation" flag that separates `ADD`/`SUB` and
`SRL`/`SRA`.

The trap: in R-type it is safe to widen the case key to `{funct7, funct3}`, but **in I-type
bit 30 is an ordinary immediate bit** for every non-shift instruction. Widening the OPIMM
case key would break `ADDI` with any immediate that happens to set bit 30 — including
`addi x1, x0, -16` (`0xFF000093`), which the existing test already relied on. The
disambiguation therefore lives *inside* the `3'b101` arm, not in the case key.

A regression guard for exactly this (`addi x21, x0, -16`, bit 30 set) is now in the
testbench.

**Bugs hit, in order:**

1. `ALU_SLT` — no such enum value; it is `ALU_SLTS`. Caught at compile.
2. `cond ? x = A ; x = B` — `?:` is an *expression* operator, not a statement selector, and
   the branch separator is `:` not `;`. A case arm also takes a single statement.
3. After fixing the syntax: *"This assignment requires an explicit cast."* A ternary between
   two enum values evaluates at the enum's **base type** (`logic [6:0]`), and SystemVerilog
   forbids implicitly assigning an integral expression into an enum-typed variable. Resolved
   by switching to an `if`/`else`, where each branch assigns a bare enum literal and no
   conversion occurs. (`alu_opcode_e'(…)` would also work but buys nothing.)

**Verification:** extended the self-checking testbench from 12 to 21 checks. All pass.
Discriminating cases: `SRLI` vs `SRAI` on a negative value must disagree (`0x3FFFFFFC` vs
`0xFFFFFFFC`) — this is what proves the bit-30 split; `SLTI` vs `SLTIU` must disagree on the
same operands; and the `ADDI` bit-30 regression guard must still return `0xFFFFFFF0`.

**Milestone: every ALU instruction in RV32I is now implemented** — both register-register
and register-immediate forms. 21 of ~37 base-integer instructions total. Remaining work is
all datapath rather than decode: `LUI`/`AUIPC`, loads, stores, branches, `JALR`.

**Note on process:** the `if`/`else` conversion on line 190 was made by Claude at my request
rather than by me — the only design-file edit not written by hand so far.

---

## 2026-08-19 — Repository and documentation setup

**Goal:** the project had grown past what could be held in working memory. Set it up as a
proper repository with documentation, so it is resumable after a break and legible to
someone else.

**Done:**

- `git init`; added `.gitignore` covering simulation artifacts (`core_tb`, `*.vcd`, `*.wlf`,
  `transcript`), the ModelSim `work/` directory, course submission tarballs, and OS noise.
- Wrote `README.md` (status, quick start, layout), `docs/ARCHITECTURE.md` (file-by-file
  reference, pipeline diagram, naming convention, hazard mechanisms, known limitations),
  `docs/ROADMAP.md` (remaining work in tiers), and this log.
- Committed the RTL, testbench, `include/`, `Makefile`, ModelSim scripts, and the two VCD
  analysis helpers. Build artifacts and the submission tarball are excluded.

**Decisions:**

- **Kept `vcdtrace.py` / `vcdsig.py` in the repo** despite being ad-hoc debug tools. They
  found two real bugs (see 2026-08-18) and signal-level VCD diffing is the technique that
  works when value-based testing does not.
- **Documented the "decoder ring" naming convention explicitly** in `ARCHITECTURE.md §3`.
  Misreading a `id_`/`ex_`/`lsu_` prefix as "the stage the instruction is in" rather than
  "the buffer the signal comes out of" has caused repeated confusion.

**Notes / risks:**

- The repository lives inside a OneDrive-synced folder. OneDrive and `.git` can interact
  badly (sync conflicts on loose objects). Consider moving the working copy outside OneDrive
  and relying on git for history instead.
- Directory nesting (`Pipelined Processor/lab2Assignment/rtl2 7/`) is a leftover from the
  course archive. Worth flattening before pushing to GitHub.
- Not yet pushed to a remote.

---

## 2026-08-18 — Tiers 1 and 2: complete the R-type integer family

**Goal:** extend beyond the 6-instruction course subset toward full RV32I, starting with the
cheapest instructions.

**Added** (7 instructions, 2 files touched):

| Instruction | `funct7` / `funct3` | ALU |
|---|---|---|
| `AND` | `0000000` / `111` | `a & b` |
| `OR` | `0000000` / `110` | `a \| b` |
| `XOR` | `0000000` / `100` | `a ^ b` |
| `SLTU` | `0000000` / `011` | unsigned `<` — **no** `$signed()` |
| `SLL` | `0000000` / `001` | `a << b[4:0]` |
| `SRL` | `0000000` / `101` | `a >> b[4:0]` |
| `SRA` | `0100000` / `101` | `$signed(a) >>> b[4:0]` |

Only `ID_Stage.sv` (decoder cases) and `ALU.sv` (operation cases) changed. Because all seven
share `OPCODE_OP`, they inherited operand selection, write-back, forwarding, and stalling
from the existing R-type path — no datapath or hazard-logic changes at all.

**Bugs caught in review:**

1. **`OR` decoded to `ALU_AND`.** Copy-paste from the `AND` line; the `funct3` was correct
   but the assigned operator was not. Caught by reading, not by simulation — the two ops
   produce the same result whenever the operands happen to be equal, so a careless test
   would have missed it.
2. **`SRA` used `<<<` instead of `>>>`** — wrong direction entirely.
3. **`SRA` still wrong after fixing the direction.** `>>>` does *not* force an arithmetic
   shift; it only sign-fills when its **left operand is signed**. `alu_operand_a_ip` is
   declared `logic [31:0]` (unsigned), so bare `>>>` behaved identically to `>>`. Fix:
   `$signed(alu_operand_a_ip) >>> …`. This is the mirror image of why `SLTS` needs
   `$signed()` on both operands and `SLTU` needs neither.

**Verification:** replaced the testbench program with a self-checking R-type test. Operands
were chosen so that a *wrong* implementation cannot pass:

- `x1 = 0xFFFFFFF0` (−16) shifted right by 2 gives `0x3FFFFFFC` under `SRL` but `0xFFFFFFFC`
  under `SRA` — the two instructions must disagree.
- `SLT`/`SLTU` on the same operands (−16 vs 12) must return `1` and `0` respectively.

All 12 checks pass. Rerunning the old forwarding program first confirmed no regression in
hazard behaviour (identical stall/forward signal timeline).

**Lesson:** the testbench is now **self-checking** (`check_reg` task, PASS/FAIL, error
count). Previously results were verified by eyeballing waveforms, which is how the earlier
autograder bugs survived so long.

---

## Prior work — Lab 2 hazard handling (course assignment, completed)

Implemented forwarding, stalling, and flushing on the provided 5-stage scaffold. Two bugs
took most of the debugging time, and **neither was detectable by checking register values** —
the forwarded *data* was always correct; only the control-signal encodings and stall timing
were wrong. They were found by writing a VCD parser and diffing our waveform against the
course's golden reference VCDs signal by signal.

1. **Wrong forward mux code for the MEM/WB path.** Emitted `MEM_RESULT_SELECT` (2) where the
   reference expected `WB_RESULT_SELECT` (3). Fixed in all four `_uses_mem` branches of
   `FWD_Control` and the corresponding case labels in `EX_Stage`.
2. **Write-back stall over-firing.** The stall asserted whenever an ID source matched the WB
   destination, even when a *newer* forwardable copy existed in EX/MEM or MEM/WB. Fixed by
   gating `src1_used`/`src2_used` to exclude those matches.

A third hypothesis — that the EX/MEM forward should use code 2 rather than 1 — was
investigated and **disproved** by a reference VCD before any code was changed.

**Lesson that shaped everything since:** value-based testing is not sufficient for a
pipeline. Control-signal encodings and timing need signal-level verification.
