# Roadmap

## Phase A — complete RV32I

30 of ~37 base-integer instructions are done — every ALU instruction in the base ISA, both
U-type, and the full load and store families. The remaining 7 are grouped below by how much
new machinery each requires. Tiers 1–6 are complete; what is left is **control flow** and
the comparator that does not yet exist.

| Tier | Difficulty | Instructions | What's new |
|---|---|---|---|
| ~~1~~ | ~~Trivial~~ | ~~`AND` `OR` `XOR` `SLTU`~~ | ✅ **done** — decoder + ALU case only |
| ~~2~~ | ~~Easy~~ | ~~`SLL` `SRL` `SRA`~~ | ✅ **done** — 5-bit shift amount; `SRA` needs `$signed(…) >>>` |
| ~~3~~ | ~~Easy~~ | ~~`SLTI` `SLTIU` `XORI` `ORI` `ANDI` `SLLI` `SRLI` `SRAI`~~ | ✅ **done** — decode only; `ALU.sv` and immediate generation both needed zero changes. `SRLI`/`SRAI` split on instruction bit 30 *inside* the `funct3=101` arm (widening the case key would break `ADDI`). |
| ~~4~~ | ~~Easy–Med~~ | ~~`LUI` `AUIPC`~~ | ✅ **done** — both route through the ALU as `operand_a + (imm<<12)`, differing only in operand A (PC vs a new `ZERO` mux source). Routing `LUI` through the ALU rather than the `uimmd` passthrough is what makes forwarding work. |
| ~~5~~ | ~~Medium~~ | ~~`LB` `LH` `LBU` `LHU`~~ | ✅ **done** — `DRAM` returns the sub-word right-aligned with zeros above, `Mem_Stage` is the only place signedness is decided. Memory was flipped to **little-endian** first, since byte selection depends on it. |
| 6a | ~~Medium~~ | ~~`SB` `SH` `SW`~~ | ✅ **datapath done** — S-type immediate, `mem_wdata` driven from `rs2` (which bypasses the ALU, which is why operand B is free for the offset), and a clocked byte-enabled write port in `DRAM` with alignment guards that suppress the write. |
| ~~6b~~ | ~~Medium–Hard~~ | *(no new instructions)* | ✅ **done** — `OPCODE_STORE` arms in both hazard units, plus **MEM→MEM store-data forwarding**: a store needs its data in MEM, one stage later than an ALU op needs operands, so `lw`/`sw` back-to-back forwards WB→MEM with zero bubbles rather than stalling. Chosen over the simpler stall because that pattern is ubiquitous in compiled code and the slack is a real property of the pipeline. The MEM mux is downstream of the EX one, so it silently corrects the EX forward for load producers with no suppression logic. Also gated `Stall_Control`'s suppression terms on per-stage write-enables — a store's `imm[4:0]` masquerading as `rd` could cancel a needed stall, and **B-type has the same defect**, so Tier 7 inherits the fix. |
| 7 | **Hard** | `BEQ` `BNE` `BLT` `BGE` `BLTU` `BGEU` | Needs a comparator unit and a **generalized `Flush_Control`** — currently it only fires on `pc_mux == ALU_RESULT` for `JAL`. The first branch is the single hardest instruction in Phase A. |
| 8 | Hard | `JALR` | Register-based target, flush, and `rd = PC+4`. |

**Deliberately deferred:** `FENCE`, `ECALL`, `EBREAK` and the whole privileged
architecture (CSRs, `mstatus`/`mtvec`/`mepc`/`mcause`, trap entry, `MRET`, precise
exceptions). This is a large, all-or-nothing layer that yields nothing demonstrable until
nearly complete. Revisit only after Phases B and C, and only if the goal becomes running
real compiled C.

### Rough effort estimate

| Block | Estimate |
|---|---|
| ~~Tier 3~~ | ✅ done |
| ~~Tier 4~~ | ✅ done |
| ~~Tier 5~~ | ✅ done |
| ~~Tier 6a (store datapath)~~ | ✅ done |
| ~~Tier 6b (store hazards)~~ | ✅ done |
| Tiers 7–8 (control flow) | ~3.5 h |
| **Phase A remaining** | **~3.5 h focused; budget ~6 h** |

Tier 7 is the cliff — the first branch changes shared infrastructure, so budget generously.

---

## Phase B — M extension

`MUL` `MULH` `MULHSU` `MULHU` `DIV` `DIVU` `REM` `REMU`

The multiplier is straightforward. The **divider is the real work**: it is multi-cycle, so
it forces the same structural-hazard question that a slow memory would — either stall the
whole pipeline around it, or build it as a properly handshaked multi-cycle unit. Estimated
~17–27 h.

---

## Phase C — dynamic branch prediction

Depends on Phase A Tier 7 (branches must exist first).

1. **Bimodal (2-bit saturating counter) predictor + BTB.** The hard part is not the counter
   table — it's the plumbing: predicting in IF, detecting misprediction in EX, and
   recovering the PC and pipeline state on a wrong guess.
2. **gshare** — add a global history register and XOR it into the index. Once step 1 exists
   this is a small delta.
3. **Instrument both** — count branches, mispredictions, and flush cycles; report accuracy
   and CPI impact at end of simulation.

Building both and reporting the measured delta is worth substantially more than
implementing either one alone, because it demonstrates evaluation methodology rather than
just a feature. Estimated ~17–25 h.

**Caveat:** accuracy numbers measured on small synthetic test programs are not meaningful.
Credible figures need real benchmark traces.

---

## Verification backlog

Independent of instruction work, and arguably higher-value than any single feature:

- [ ] Convert the saved forwarding/hazard test program into a **second self-checking
      testbench** so hazard behaviour is covered by an automated regression, not just the
      R-type ALU test.
- [ ] Investigate running the official **`riscv-tests` / `riscv-arch-test`** compliance
      suite. "Passes the official RV32I compliance suite" is a far stronger claim than
      "passes my own tests."
- [ ] Consider **differential testing** against a golden ISA simulator (Spike): run the same
      program on both and compare architectural state instruction by instruction.
- [ ] Add a proper **assembler step** — hand-encoding instruction bytes into `instr_RAM` is
      slow and error-prone. Even a small Python assembler would pay for itself.
