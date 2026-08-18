# Engineering Log

Reverse-chronological record of what changed, what broke, and why decisions were made.

**Format:** one entry per working session. Record the *reasoning*, not just the diff — git
already has the diff. Bugs are worth more words than features.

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
