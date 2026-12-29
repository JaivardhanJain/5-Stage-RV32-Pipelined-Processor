# Engineering Log

Reverse-chronological record of what changed, what broke, and why decisions were made.

**Format:** one entry per working session. Record the *reasoning*, not just the diff — git
already has the diff. Bugs are worth more words than features.

---

## 2026-12-29 — SoC, part 1: memories moved out of the core

**Changed:** `Instr_Mem` was inside `IF_Stage` and `DRAM` inside `Core`. Both now sit beside the core,
which has an instruction port (`imem_*`) and a data port (`dmem_*`). An SoC can now put an address
decoder between the core and its memory, UART and timer. The memories themselves did not change.

**Behaviour is identical.** `core_tb` prints the same output (294/294), all 49 riscv-tests take the same
number of cycles, CPI is still 13022 cycles, and the random programs pass 40/40. All 20 injected memory
bugs are still caught. Not synthesized again.

### Design decisions

- **Each testbench connects the memories itself**, instead of sharing a wrapper module. The core is
  still `core_proc`, so everything that looks inside it kept working, and no build list changed.
- **The data port carries the load/store type**, not byte enables. That kept this step to wiring only.
  `DRAM` still turns the type into byte enables. AXI will need them on the bus (step 6).
- **`dmem_gnt_ip` is not a wait signal.** It looks like one, but the core cannot stall in MEM, so a load
  or store without a grant is lost. Every device must answer in one cycle until step 6.

### Bug fixed on the way

Inside `IF_Stage`, `Fetch` was connected to `mem_gnt_req`, a name that does not exist in that module.
Verilog silently creates an unconnected wire for that. It did no harm because `Fetch` never uses the
input. It is now connected to the real grant.

---

## 2026-12-29 — A separate adder for jump targets: 45 to 60 MHz

**Changed:** `EX_Stage.sv` only. `JAL` and `JALR` targets come from a new adder, `jump_sum`, instead of
`alu_result`.

| 64 KB memories, after routing | WNS | MHz | LUTs | CPI |
|---|---|---|---|---|
| part 2b (below) | -10.367 | 44.7 | 3469 | 1.177 |
| **with the jump adder** | **-4.756** | **59.7** | 3453 | 1.177 |

Same setup as part 2b: Vivado 2020.2, xc7z020clg484-1, core only, 12 ns target (not met), one run each.
The gain is far larger than the 1 MHz or so that placement luck could explain. The run used a scratch
copy with the same logic. Still 0 latches.

**The problem.** The timing report showed forwarding → multiplier → ALU result mux → jump target →
flush check → next PC, all in one cycle. No instruction uses that whole path: a multiply never jumps,
and a jump never multiplies. But both share the `alu_result` bus, and the timing tool looks at
the wires, not at which instructions can happen, so it had to allow for it.

**The fix.** A jump only needs `alu_operand_a + alu_operand_b`, so it gets its own adder on the same
forwarded operands. The ALU still works out the same sum, but nothing uses it for the target.

**Alternatives.**

- **Split the multiplier across EX and MEM.** It also shortens this path, but a product needed by the
  next instruction would cost a stall. It is still the next step if more speed is needed.
- **Tell Vivado to ignore the path** (a false path constraint). That costs no hardware, but nothing
  checks that the claim stays true if the design changes.

**What is slowest now.** Forwarding → multiplier → EX/MEM buffer, 16.75 ns. Paths starting at a loaded
word are just as slow.

**Checks on the real files:** `core_tb` 294/294, riscv-tests 49/49, CPI still 13022 cycles, random
programs 40/40.

---

## 2026-12-29 — Synthesis clean-up, part 2b: block RAM

**Result:** both memories are now real block RAM, with the same CPI. The clock got slower.

| Check | Result |
|---|---|
| `core_tb` | 294/294, up from 257. Phases 1-9 print the same output as before |
| riscv-tests | 49/49 |
| CPI | 1.177, still 13022 cycles |
| random programs without a leading `NOP` | 40/40. 9 of 40 failed before |

### Design decisions

- **The block RAM's output is the MEM/WB register for loads.** Block RAM returns data a clock edge
  after the address. There was already a register at that point, so the RAM takes its place, and
  picking the byte and extending the sign moves from MEM to WB. Loads reach WB in the same cycle as
  before, so forwarding and stalls did not change. The alternative was sending the address at the end
  of EX, before the EX/MEM register, which adds the RAM's address setup to the slowest stage.
- **One 32-bit word per row, with four byte enables.** Block RAM is built this way. `SB` copies its
  byte into all four positions and enables one of them, so no shifter is needed.
- **Addresses past the end are checked.** Only some address bits pick the row, so otherwise a store
  past the end would overwrite a word near address 0.

### Bug fixed: the instruction at address 0 never ran

`Fetch` sent no request during reset, and the PC moved to 4 as soon as reset ended. It now requests on
every cycle. The next PC is 0 during reset, so instruction 0 is already read when reset ends.

### Mistake: a check in the wrong place

The first version compared the fetch address with the memory size **before** the read. That address is
the next PC, the last thing EX works out, so the comparison went on the end of the slowest path. It
now checks the saved address after the read, where there is plenty of time. Every simulation gave the
same result for both versions; only the timing report showed the difference.

### Synthesis result

Vivado 2020.2, xc7z020clg484-1, core only, after routing, 12 ns target (not met). MHz is
1 / (12 ns - WNS):

| | WNS | MHz | LUTs | block RAMs | latches |
|---|---|---|---|---|---|
| after 2a, small stand-in memories | -7.604 | 51.0 | 3512 | 2 | 0 |
| 2b, first version, 64 KB each | -11.428 | 42.7 | 3473 | 32 | 0 |
| **2b, 64 KB each** | **-10.367** | **44.7** | 3469 | 32 | 0 |
| 2b, 8 KB each | -9.509 | 46.5 | 3465 | 4 | 0 |

Each row is one run, so differences of about 1 MHz could be placement luck. The memories here were
filled from a file and kept with `dont_touch`, because `Core` has no outputs.

**Why it is slower.** With 8 KB the slowest path starts at the loaded word, which is the price of
moving the byte selection to WB. With 64 KB, paths from the forwarding logic are just as slow. All of
them then go through the multiplier and on to the next PC.

### Testing the tests

Phase 10 covers the first instruction, every byte lane for all loads and stores, and addresses past
the end. All 20 injected memory bugs are caught. Phases 1-9 alone miss 7 of them.

A side effect: 64 KB memories now compile in under a second in Icarus. Before, they did not finish in
two minutes, because the old read block was sensitive to every byte.

---

## 2026-12-28 — Synthesis clean-up, part 2a: no latches

**Changed** only what hardware cannot build. Behaviour is identical: `core_tb` prints the same output,
all 49 riscv-tests take the same number of cycles, and the CPI run is still 13022 cycles.

| Problem | Where | Fix |
|---|---|---|
| **Latches** | immediates and operand muxes in `ID_Stage`, load read in `DRAM` | give every output a value on every path |
| High-Z (`'bz`) and `'x` values | `ID_Stage`, `DRAM`, `Instr_Mem`, `Mem_Stage`, `WB_Stage` | 0. FPGA wires cannot float |
| `===` and `!==` | `FWD_Control`, `Flush_Control`, `Stall_Control` | `==` and `!=`, safe once nothing is high-Z |
| `=` in a clocked block | `Mem_Stage` | `<=`, so the result does not depend on simulation order |

**Why there were latches.** Each immediate was set only inside its own `case` arm, so for any other
instruction it had to keep its old value. Holding a value without a clock is a latch. They are now
continuous assigns. The blocks use `always_comb`, which lets tools warn if a latch comes back.

### Synthesis result

Vivado 2020.2, xc7z020clg484-1, core only, with stand-in memories:

| | latches | flip-flops | LUTs | DSPs |
|---|---|---|---|---|
| gshare core, before the clean-up (after routing) | 95 | 2301 | 3391 | 4 |
| RV32IM core, after it (synthesis only) | **0** | 2338 | 3487 | 4 |

The two rows are different stages of the flow and the second core also has the divider, so only the
latch column is a fair comparison. `DRAM` and `Instr_Mem` were synthesized on their own: 0 latches.

**`DRAM` cannot stay as it is.** Just 64 bytes of it took 512 flip-flops and 2713 LUTs, nearly as many as
the whole core, because a combinational read cannot use block RAM. That is part 2b, above.

### A result that meant nothing

The first run also said 0 latches, but of an empty design. `Core` has no outputs, so Vivado removed all
of it. Counting flip-flops next to the latches shows the difference.

---

## 2026-12-28 — M extension: the core is RV32IM

**Added** `MUL`, `MULH`, `MULHSU` and `MULHU` in the ALU (2026-12-26), then `Divider.sv` for `DIV`,
`DIVU`, `REM` and `REMU`, with a stall that holds IF, ID and EX until a divide finishes.

### Result

| test | result |
|---|---|
| riscv-tests | 49/49: 41 rv32ui + 8 rv32um |
| `core_tb` | 257/257, up from 174 |
| 40 random programs mixing divides with loads, stores, multiplies and branches | all match a model |
| CPI benchmarks | 1.177, unchanged: they contain no multiplies or divides |

### Decisions

- **One 33 × 33 signed multiplier for all four multiplies.** The extra top bit makes signed and
  unsigned operands look the same to it. Written as `*`, so that synthesis can use DSP blocks.
- **Multiply in one cycle for now.** It needs no new hazard logic. It is on the slowest path, so it may
  be split across EX and MEM once synthesis can measure the gain.
- **A restoring divider, one bit per cycle.** Divides are rare, so small matters more than fast.
- **A separate `div_busy`, not the existing `stall`.** The load-use stall puts a bubble in EX, which
  would erase the divide.
- **The divider has its own saved copy of the operands**, because their producers leave the pipeline
  while it runs.

### Bugs along the way

- **The new dividend bit went in at the top.** `{quotient[31], remainder}` never shifts the remainder.
  Both orders are 33 bits, so it compiled without a warning.
- **The multiply result never left the ALU.** It was written to `mul_result` and not `alu_result_op`, from
  the operands without their sign bits.
- **Smaller ones the compiler caught:** port list punctuation, a missing `;` after the divider, and a
  `? :` with no middle value.

### Found by the random programs

**The instruction at address 0 is skipped after reset**, and always was. The official tests and
`core_tb` both start with a NOP, which hid it. Left for the move to block RAM, and recorded under
Known limitations.

### Tests

Phase 9 has 83 checks: seven operand pairs through all eight instructions, forwarding into a divide at
distances 1 to 3, the instructions around a divide, and a divide on the wrong path. It also checks
that each divide holds the pipeline for exactly 33 cycles.

30 bugs were injected into copies of the design. The first version of phase 9 caught 27. The other
three let an unfinished divide write its register early:

- The right answer overwrites the early ones, so no value check can see it. Counting the writes does.
- Two of the three are harmless alone. `alu_valid` and `NO_WRITEBACK` each block the early write, so it
  only happens when both are removed.

---

## 2026-12-25 — gshare: CPI 1.216 → 1.177

**Changed** the BHT row from `pc[9:2]` to `pc[9:2] ^ ghr`, where `ghr` holds the results of the last 8
branches. The row used for each guess now travels to EX and back.

### Result

| program | CPI, 2-bit | CPI, gshare | wrong branches, 2-bit | wrong branches, gshare |
|---|---|---|---|---|
| array_sum | 1.016 | 1.016 | 2 | 2 |
| bubble_sort | 1.308 | 1.277 | 233 | 184 |
| fib (recursive) | 1.214 | 1.141 | 231 | 51 |
| linked_list | 1.016 | 1.016 | 2 | 2 |
| sieve | 1.138 | 1.152 | 70 | 87 |
| **all** | **1.216** | **1.177** | **538** | **326** |

13446 cycles became 13022, 3.2% fewer, and 30.2% fewer than the original baseline. 87% of branches are
guessed right, up from 78%. `core_tb` passes 174/174 and riscv-tests 41/41.

`sieve` got slightly worse. gshare spreads one branch over several counters, and each has to learn.
Jumps are unchanged: `fib`'s returns (292 of 930 wrong) need a return address stack.

### Decisions

Variants measured on scratch copies of the core before the change:

| variant | CPI |
|---|---|
| **8 bits of history, counters start at 2** | **1.177** |
| 8 bits, counters start at 1 | 1.199 |
| 6 bits, start at 2 | 1.186 |
| 4 bits, start at 2 | 1.198 |
| 8 bits, start at 2, row worked out again in EX | 1.189 |
| 8 bits, start at 2, history updated in IF with the guess | 1.178 |
| no history, start at 2 | 1.216 |

- **Counters start at "weakly taken".** Most branches are taken, and with history many counters are
  used for the first time. Without history the starting value made no difference.
- **Carry the row, don't recompute it.** The history has changed by the time a branch is in EX.
- **Update the history in EX, not in IF.** Updating in IF with the guess keeps it more current, but
  needs repairing after every wrong guess. It gained nothing here.
- **These settings were chosen on the same five programs that measure them**, so the result may
  flatter the design. Programs not used for tuning would be a fairer test.

### Bugs along the way

- **The guess did not use the history.** The XOR was applied only to the row sent to EX, so the guess
  read one counter and EX trained another. It compiled, and against a model it gave 14,957 wrong
  guesses in 200,000 random steps.
- **`2'b2`** is not a legal literal, because `b` means binary.

### Tests

Exact flush counts depend on the predictor, so two phase 8 values changed: nested loops 6 → 5, and the
branch that stops being taken 5 → 8. The new values come from a separate timed model, which also
reproduced the old ones. Two cases were added:

- **An alternating branch behind a load.** 6 flushes, against 26 for the 2-bit predictor.
- **A jump that shares a BHT row with a never-taken branch.** Counters that start at "taken" had
  hidden the "jump stored as a branch" bug from the older test.

All 27 bugs injected into copies of the design are caught by phase 8. Phases 1–7 catch 4.

---

## 2026-12-24 — 2-bit branch predictor + BTB: CPI 1.564 → 1.216

**Added** `Branch_Predictor.sv`: 256 two-bit counters (BHT) and a 64-entry branch target buffer.
IF follows its guess, the guess travels with the instruction, and EX checks it.

### Result

| program | CPI before | CPI after | branches guessed wrong |
|---|---|---|---|
| array_sum | 1.490 | 1.016 | 2 of 64 |
| bubble_sort | 1.661 | 1.308 | 233 of 1085 |
| fib (recursive) | 1.477 | 1.214 | 231 of 465 |
| linked_list | 1.490 | 1.016 | 2 of 64 |
| sieve | 1.627 | 1.138 | 70 of 763 |
| **all** | **1.564** | **1.216** | **538 of 2441** |

17304 cycles became 13446, 22.3% fewer, and 27.9% fewer than the original baseline. The model had
predicted 1.216. 78% of branches and 69% of jumps are guessed right.

Two weak spots remain. `bubble_sort`'s "should I swap?" branch depends on random data. `fib` returns
to different callers, and the BTB remembers only the last one: 292 of its 930 jumps are wrong.

`core_tb` passes 170/170 and riscv-tests 41/41.

### Decisions

- **Two separate tables.** The BTB says *where* an instruction goes, the BHT says *whether* it
  will. They can be different sizes, and gshare would change only the BHT index.
- **Look up every PC.** IF has not decoded the instruction, so it cannot know it is a branch. A BTB
  hit is what tells it.
- **The BTB has tags, the BHT does not.** Without the tag, an ordinary instruction that shares a
  row would be guessed as a jump. A shared counter can only make a branch's guess less accurate.
- **Jumps skip the counter.** They are always taken, and only branches train the counters.
- **Only taken instructions enter the BTB.** A miss already means `PC + 4`, which is the right guess
  for a branch that is not taken.
- **Train on the real result, from EX.** Training on the guess would only reinforce it.
- **The guess travels down the pipeline.** By the time EX checks it, IF is guessing about another
  instruction.
- **`taken_op` and `flush_en` are now separate.** "It jumped" and "the guess was wrong" were the
  same question before. Likewise `actual_target` and `next_PC_addr_op`: when a branch was guessed
  taken and was not, fetch must go to that branch's own `PC + 4`.
- **The `ALU_RESULT` case in IF was removed.** It redirected on any jump in EX, so a correctly
  guessed jump would have redirected twice.
- **Built in steps.** First the module alone, checked against a separate model over 200,000 random
  steps. Then the check in EX with the guess fixed at "not taken", which left CPI at exactly 1.564.
  Only then the real guess.

### Bugs along the way

- **BTB lookup:** a hit also required `btb_is_branch`, so jumps would never have hit.
- **Counter training:** it used the instruction in IF (`lookup_` signals) and its guess, not the
  instruction in EX and its result. A later version wrote the right row but still read the wrong
  one, which compiles and is sometimes correct.
- **BTB write:** jumps were first stored with `btb_is_branch` = 1, which sends them to a counter
  that jumps never train.
- **`flush_en`:** the two mistakes were joined with `&&` instead of `||`, so a wrong direction alone
  did not reliably flush. That would have given wrong results, not just lost cycles.
- **`Next_PC`:** the guess was first placed inside the old `pc_mux_ip` case. That signal describes
  the instruction in EX, so the guess for the one in IF was sometimes ignored but still recorded
  as followed.
- **Widths and names:** 32-bit ports declared as 1 bit, and an `assign` to a misspelled name.
  Verilog accepts both silently, the second by creating a new 1-bit wire.

### Tests

Phases 1–7 caught only 4 of 17 bugs injected into copies of the predictor and its wiring, because
EX repairs a wrong guess and the results still come out right. Phase 8 (23 checks) also counts
flushes, and catches all 17. Its first version missed two, a counter that wraps below 0 and a
predictor that ignores its counters, so a branch that stops being taken was added.

### CPI harness

`taken` used to be counted from flushes, which now means wrong guesses. It reads the real outcome,
and wrong branch and jump guesses are reported separately. New calibration program
`cal_predict`: a 10-pass loop, by hand 30 instructions + 2 wrong guesses × 2 = 34 cycles.

---

## 2026-12-23 — Register file write-through: CPI 1.686 → 1.564

**Changed** `Register_File.sv` to return a value in the same cycle it is written, and removed the
write-back stall from `Stall_Control.sv`.

### Result

| program | CPI before | CPI after |
|---|---|---|
| array_sum | 1.498 | 1.490 |
| bubble_sort | 1.988 | 1.661 |
| fib (recursive) | 1.525 | 1.477 |
| linked_list | 1.498 | 1.490 |
| sieve | 1.647 | 1.627 |
| **all** | **1.686** | **1.564** |

18644 cycles became 17304, 7.2% fewer, which is what the model predicted. `bubble_sort` gains
most: its `lw`, `lw`, `bge` sequence lost three cycles, one load-use stall and then a write-back
stall for each loaded value. It now loses only the first. `core_tb` passes 147/147 and
riscv-tests 41/41.

`cal_stalls` now expects 8 cycles instead of 9, because the write-back stall it contained no
longer exists.

### Problem

A register takes its new value at the clock edge that ends the cycle. An instruction in ID that
reads a register while WB is writing it therefore gets the old value. This is the distance-3
case: the producer is three instructions ahead, too old for the forwarding muxes in EX.

The core handled this by stalling for a cycle. In the baseline that cost 1338 of 18644
cycles (7.2%), the third-largest loss after branches and jumps.

### Fix

The new value is already on the register file's write port, so each read port returns it directly
when all three of these hold:

1. **`we_a_ip` is high.** An address means nothing without its enable, the same rule as the
   Tier 6b stall gating.
2. **The write address equals the read address.**
3. **The register is not `x0`.** Instructions can name `x0` as their destination, and a return
   (`jalr x0, 0(ra)`) does. Without this check a read of `x0` could return that value.

With that in place, the write-back stall was removed from all four `Stall_Control` arms. The
load-use stalls stay.

### Decisions

- **Write-through, not a flip-flop clocked on the opposite edge.** It keeps the design on one
  clock edge. The cost is a longer combinational path: the WB mux, then the register file's
  output mux, then decode's operand mux, all in one cycle.
- **Two steps, in this order.** Adding write-through first is safe, because the stalls mean it is
  never needed. Removing the stalls first would break the core.
- **The stall-suppression gating from Tier 6b step 5c is now unused.** It only refined the
  write-back stall. `src1_used`, `src2_used`, the two `_write_en` signals and the inputs feeding
  them are still in `Stall_Control`, to be removed separately.

### Negative controls

Run on scratch copies before the change was made:

| variant | `core_tb` | riscv-tests | CPI |
|---|---|---|---|
| write-through, stalls removed | 147/147 | 41/41 | **1.564** |
| stalls removed, no write-through | 126/147 | not run | wrong results |
| write-through without the `x0` check | 145/147 | 39/41 | – |

The last two rows show the suites catch a mistake in either half.

### Bugs along the way

Port A, first version:

- It compared `raddr_a_op`, the value read, instead of `raddr_a_ip`, the register number. That
  also made the output depend on itself.
- It returned `RegisterFile[waddr_a]`, which is still the old value until the clock edge. The new
  one is `wdata_a_ip`.

Port B, first version: it used `we_b_ip`, `waddr_b_ip` and `wdata_b_ip`, which do not exist. The
register file has two read ports but one write port, so both reads compare against the same `_a`
write signals.

---

## 2026-12-23 — Baseline CPI: 1.686 with no branch predictor

**Added** `tests/cpi/`: a measuring testbench (`cpi_tb.sv`), five benchmarks, three calibration
programs and a runner (`cpi.py`). No RTL changed.

### Result

| program | instructions | cycles | CPI | load-use | write-back | branch | jump |
|---|---|---|---|---|---|---|---|
| array_sum | 257 | 385 | 1.498 | 0 | 0.008 | 0.490 | 0 |
| bubble_sort | 3228 | 6417 | 1.988 | 0.163 | 0.327 | 0.498 | 0 |
| fib (recursive) | 4877 | 7435 | 1.525 | 0 | 0.048 | 0.096 | 0.381 |
| linked_list | 257 | 385 | 1.498 | 0 | 0.008 | 0.490 | 0 |
| sieve | 2442 | 4022 | 1.647 | 0.081 | 0.020 | 0.545 | 0 |
| **all** | **11061** | **18644** | **1.686** | **0.066** | **0.121** | **0.331** | **0.168** |

The last four columns are cycles lost per instruction. 75% of branches (1829 of 2441) are
taken, and the core always guesses "not taken", so branches are the largest loss.

### Method

**1. Count at EX.** A flush only kills what is in IF and ID, so an instruction that reaches EX
always completes. Each cycle EX therefore holds either a real instruction or a bubble:

```
cycles = instructions + load-use + write-back + branch + jump bubbles
CPI    = cycles / instructions
```

**2. Tag every bubble with its cause.** The testbench labels a bubble when it is created and
moves the label down the pipeline with it:

| event | tag | cycles lost |
|---|---|---|
| stall, EX holds a load whose result ID needs | load-use | 1 |
| any other stall | write-back | 1 |
| flush, EX holds a branch | branch | 2 |
| flush, EX holds `JAL` or `JALR` | jump | 2 |

Whether EX holds a real instruction comes from the fetch's valid bit, which is tracked
separately from the tags. A bubble with no tag is reported as "unexplained" and fails the run.

**3. Time only the benchmark.** Counting starts when the instruction at `bench_start` enters EX
and stops when the one at `bench_end` does. Reset and pipeline fill are excluded.

**4. The overall CPI is total cycles / total instructions,** not the mean of the five CPIs, so
longer programs weigh more.

### Checking the measurement

- **Calibration programs** (`cal_*`) with cycle counts worked out by hand. The runner fails if
  one is off.
- **Result checks:** each benchmark must also compute the right answer (`fib(12) = 144`).
- **An independent model:** a throwaway Python simulator, written from the pipeline's stall and
  flush rules rather than from the RTL, matched every counter on all eight programs. It is not
  in the repo.

### Bugs in the measurement

- **Killed instructions were counted as completed.** The first version treated a zero opcode in
  EX as a bubble. But when the IF/ID valid bit is low, decode drives the instruction to `z`, so
  one of the two slots killed by each flush arrived in EX with a non-zero opcode. CPI read
  1.338. `cal_control` caught it. Fixed by following the valid bit.
- **`fib` used the `call` pseudo-instruction,** which stays an `auipc` + `jalr` pair unless the
  linker relaxes it, and the build uses `--no-relax`. That added an instruction per call and
  turned every `JAL` into a `JALR`. Fixed by writing `jal`.

### What it says about the next step

Upper bounds, from subtracting the lost cycles and changing nothing else:

| if removed | CPI |
|---|---|
| all write-back stalls | 1.565 |
| all branch losses | 1.355 |
| all branch and jump losses | 1.187 |

The Python model was then used to estimate specific designs. **These are predictions, not
measurements of RTL:**

| design | CPI | fewer cycles |
|---|---|---|
| register file write-through | 1.564 | 7.2% |
| `JAL` resolved in ID | 1.644 | 2.5% |
| branches, `JAL` and `JALR` resolved in ID | 1.551 | 8.0% |
| bimodal, 256 counters + 64-entry BTB, resolved in EX | 1.366 | 18.9% |
| gshare, 256 counters, 8-bit history, same BTB | 1.354 | 19.7% |
| write-through + that gshare | 1.197 | 29.0% |
| write-through + that gshare + resolved in ID | 1.346 | 20.1% |

- **Resolving in ID saves one cycle per taken branch but needs the operands a stage earlier,**
  so a branch right after the instruction that sets its operand stalls: 1 cycle for an ALU
  result, 2 for a load. In `sieve` that cancels the gain.
- **With a predictor it is a net loss:** the operand stalls hit every such branch, while the
  saved cycle only applies to the few that are mispredicted.
- **gshare barely beats bimodal here.** The programs are short, so tables are still warming up.
  The model also updates history immediately, which is slightly optimistic.

### Limits

Five small hand-written programs, not compiled code or a standard benchmark. Quote the CPI with
that qualification.

---

## 2026-12-22 — Official riscv-tests: 41 of 41 rv32ui programs pass

**Added** a harness in `tests/riscv/` that builds and runs the official `riscv-tests` rv32ui
programs. No logic changed. The only RTL edit makes `PARAM_MEM_length` a `parameter` instead of
a `localparam` in `Instr_Mem` and `DRAM`, so a testbench can ask for more than 1 KB.

### Why

Every earlier check was written by the same people who wrote the design, so a misreading of the
spec would be in both. These programs are independent.

### What was run

One program for each of the 37 implemented instructions, plus `simple`, `ld_st`, `st_ld` and
`fence` (upstream commit `d11abcf`). Two were skipped: `fence_i` (`FENCE.I` is not implemented)
and `ma_data` (needs misaligned accesses to work). `FENCE` matches no decode arm and retires as
a NOP, which is sufficient for one in-order hart with no cache.

This is **not** the `riscv-arch-test` compliance suite, and does not justify "compliant".

### Decisions

- **A custom environment header.** The official one sets up CSRs, installs a trap handler and
  finishes with `ECALL`. The suite is designed to have this layer replaced. The test cases are
  unmodified.
- **Results are reported by a store to `TOHOST`,** outside memory, and the testbench watches
  the data memory's write port. A program that never reports is a TIMEOUT, never a pass.
- **`-march=rv32i`,** so the assembler rejects any instruction the core does not have.
- **8 KB of memory, not 64 KB.** `DRAM`'s `always @(*)` read is sensitive to every byte, and
  Icarus compile time grew roughly with the square of the size: 1.4 s at 4 KB, 4.5 s at 8 KB,
  22 s at 16 KB, unfinished after 2 minutes at 64 KB. The largest image is under 4 KB.

### Negative control

Eight bugs were injected into copies of the design. The official programs caught seven. They
**missed** `JALR` leaving bit 0 of the target set, which testbench phase 7 does catch. The two
suites cover different things, so both stay.

---

## 2026-12-22 — Tier 8: JALR, and Phase A complete

**Added** `JALR`: one decode arm in `ID_Stage`, one line in `EX_Stage`, and one label in each
hazard unit. **All 37 targeted RV32I instructions are implemented** (`FENCE`, `ECALL` and
`EBREAK` stay deferred). **147 checks passing.**

### Why it was small

`JALR` is `JAL` with a different target: `rs1 + imm` instead of `PC + imm`. It reuses `JAL`'s
path (ALU computes the target, `pc_mux = ALU_RESULT`, `rd = PC + 4`), so `Flush_Control`,
`WB_Stage` and `Core` did not change. Its immediate is I-type, which the operand-B mux already
builds and sign-extends.

### Decisions

- **Bit 0 is cleared in the PC block, not in the ALU.** The spec forms `rs1 + imm` and then
  zeroes bit 0. An ordinary `ADD` needs its bit 0, so the ALU is the wrong place.
- **It is cleared for `JAL` too, with no check of the opcode.** `JAL`'s PC and offset are always
  even, so the bit is already 0 and a condition would add logic for nothing.
- **It is cleared on the sum, not on `rs1`.** `95 + 1` must give 96. Clearing `rs1`
  first would give `94 + 1 = 95`. Phase 7 has a case for exactly this.
- **It shares the I-type hazard arms,** since it reads only `rs1`, in EX. `JAL` reads no
  registers and needed neither.

### Bug

The first decode arm was a copy of `JAL`'s, still using `PC` and the J-immediate. The suite
passed, because no test contained a `JALR`. Decoding an I-type word as J-type reads the `rs1`
and `funct3` bits as part of the offset.

### Verification: phase 7

42 checks, one program per case as in phase 6: even and odd targets, a negative offset, `rs1`
produced 1–3 instructions earlier by `addi` or `lw`, the same with `rd == rs1`, and a function
called from two places. That function is a bare return, so it needs `ra` while the call is still
writing it; the write-back stall covers it.

**Negative control:** 11 bugs injected one at a time into copies of the design were all caught
by phase 7. Phases 1–6 caught only the two that break flushing for branches as well. In
particular, dropping `JAL`'s flush went unnoticed by phases 1–6, so phase 7 also closes an old
gap in the `JAL` coverage.

### Known-unfixed

- A target with bit 1 set (not 4-byte aligned) should raise an exception. There are no
  exceptions, so it fetches a misaligned word.
- `JALR`'s `funct3` must be 000 and is not checked.

---

## 2026-12-22 — Tier 7: the six branches, and a load-stall bug

**Added** `BEQ` `BNE` `BLT` `BGE` `BLTU` `BGEU`: B-type decode, a new `Comparator.sv`, a
branch-target adder in EX, a conditional `Flush_Control`, and branch support in both hazard
units. **Fixed** a missing `OPCODE_LOAD` arm in `Stall_Control` that predates this tier.
**36 of 37 RV32I instructions, 105 checks passing.** Only `JALR` remains (not counting the
deferred `FENCE`/`ECALL`/`EBREAK`).

### The organising fact: a branch needs two answers, and there is one ALU

A branch must compare `rs1` with `rs2` *and* compute `PC + offset`. `JAL` only needs the
target, so it uses the ALU. For a branch, the registers keep the ordinary operand ports and
the **target** gets its own adder, fed by `pc_branch_offset`, which was already plumbed from
ID to EX and unused.

This is the opposite of how the store was resolved. There the ALU took the address, so `rs2`
needed a private channel and its own forwarding codes. Here both registers stay on operands A
and B, so the comparator reads the outputs of the **existing** forwarding muxes and no new
mux, forwarding code or select line was needed.

### Decisions

- **The immediate has no `operand_b_mux` code.** Operand B carries `rs2`. The offset has only
  one possible source, so there is nothing to select.
- **`comparator_func` is a cast of `funct3`.** The enum values were chosen to equal the B-type
  `funct3` encodings. The two reserved encodings (010, 011) hit the comparator's `default`,
  which reports not-taken and not-valid, so they behave as NOPs.
- **The enable is applied inside `Comparator`,** not by its consumers. The default function is
  `COMP_BEQ`, and non-branch operands are often equal (or high-Z), so an ungated result would
  be spurious. This is the same lesson as 5c: state the condition once.
- **`next_PC_addr_valid_op` means "the address is usable", not "taken".** The taken decision
  lives only in `Flush_Control`.
- **`Flush_Control` needs the condition, not just the instruction type.** `pc_mux ==
  BRANCH_RESULT` says "this is a branch" and is decided in ID, before anything is compared.
  ORing it in alone would make every branch an unconditional jump. ORing it in *under*
  `alu_valid` would mean no branch ever flushes, because a branch leaves the ALU at `ALU_NOP`.
  Each kind of redirect therefore carries its own condition.
- **Branches stall and forward exactly like R-type.** Both operands are consumed in EX, so
  there is no asymmetry like the store's. `FWD_Control` shares one arm:
  `OPCODE_OP, OPCODE_BRANCH`.
- **`IF_Stage` needed no change.** `flush_en` already redirects to `next_PC_addr_op`, and a
  not-taken branch falls through its `default` to `PC + 4`.

### The bug that was already there: loads never stalled

`Stall_Control` had no `OPCODE_LOAD` arm, so loads took the `default` and never waited for
their base register. It was noticed while reading the file for 7.6 and confirmed with a test:

| producer of the base | distance 1 | 2 | 3 | 4 |
|---|---|---|---|---|
| `addi` | ok | ok | **wrong** | ok |
| `lw` | **wrong** | ok | **wrong** | ok |

`lw` at distance 1 is pointer chasing (`p = p->next`): the second load used the first one's
*address* as its base. At distance 3 the load read the register file in the cycle it was being
written. A load reads only `rs1`, in EX, so it needs exactly the I-type stalls, and the fix was
the label `OPCODE_OPIMM, OPCODE_LOAD`. The first five test phases never placed a load that
close to its base's producer. `JALR` also reads `rs1` in EX and will need the same treatment.

### Bugs, in the order they happened

1. **Incomplete branch arm.** The first version built `B_IMM` but never assigned
   `pc_branch_offset` or `pc_mux_inter`, and its `funct3` case was empty.
2. **Type name used as a signal:** `comparator_func_code_op <= comparator_func_code`. The
   signal is `comparator_func`; the `_code` name is the typedef.
3. **ID/EX assignments missing** from the normal (non-flush) path, which would have held
   `comparator_en` at 0 forever.
4. **`BGE` written as `>`.** It must be taken on equality. `BGEU` was correct.
5. **Decorative enable.** `comparator_en_ip` was declared and unused, so `valid` was high for
   ordinary instructions. Gating on it fixed both.
6. **Undeclared signals on the comparator instance,** including separate operand signals that
   would have needed a second pair of forwarding muxes. It now takes `alu_operand_a`/`_b`.
7. **New `Flush_Control` ports left unconnected.** They floated, `flush_en` became `x` on a
   branch, and `if (x)` is false, so no branch would have been taken. iverilog reported
   nothing and the suite still passed, because no test contained a branch.
8. **Precedence:** `A || B && ~reset` guards only `B`. Fixed with parentheses.
9. **Stall code pasted into `FWD_Control`.** The two units answer different questions: "must
   we wait?" and "where is the newest value?"

### Verification: phase 6

Phases 1–5 share one program that nearly fills instruction memory, and need disjoint registers
because the `#` delays do not gate execution. Phase 6 instead **resets the core and loads a
small program per case**, so neither constraint applies.

A branch test must prove an instruction did *not* execute. Each branch is followed by two
poison `addi`s and a target, each writing its own register: `4` means only the target ran
(taken), `7` means everything ran (not taken).

The 52 checks cover all six branches on equal operands and on -1 vs 1; an operand produced 1–3
instructions earlier by `addi` or `lw`, on either source, taken and not taken; load bases at
the same distances; a backward-branch loop; a flushed `sw` and `jal`; and a branch's immediate
bits posing as `rd` in EX and in MEM.

**Negative control:** 15 bugs were injected one at a time into copies of the design. Phase 6
caught all 15. Phases 1–5 caught one (the ungated MEM-stage stall suppression). A zero-extended
branch offset is caught by exactly one check, the backward loop.

Two traps hit while writing it: `dist` is a reserved SystemVerilog keyword, and `32'h99?` parses
as part of the number because `?` is a legal digit. An earlier scratch bench also changed
`reset` on a clock edge and lost an instruction, so phase 6 only changes it on a negedge.

### Known-unfixed

- `IF_Stage`'s `unique case` has no explicit `BRANCH_RESULT` arm. It is functionally correct
  through `default`, and iverilog ignores `unique`.
- `B_IMM`, like the other immediates, is only assigned in its own decode arm, so it infers a
  latch. For the synthesis cleanup.
- No branch prediction: every taken branch costs 2 cycles. Record a baseline CPI before
  adding a predictor.

---

## 2026-12-20 — Tier 6b: store hazard handling, and MEM→MEM forwarding

**Added** an `OPCODE_STORE` arm to both hazard units, a second store-data forwarding path
that acts in MEM rather than EX, and write-enable gating on the stall-suppression logic.
Touched `FWD_Control.sv`, `EX_Stage.sv`, `Mem_Stage.sv`, `Stall_Control.sv`, `ID_Stage.sv`,
`Core.sv`, `testbench/core_tb.sv`. **30 of ~37 RV32I, 53 assertions passing.** Stores are
now complete: datapath *and* hazards.

### The problem Tier 6a left behind

6a drove `mem_wdata` from `RF[rs2]` and built the `DRAM` write port, but neither hazard unit
had an `OPCODE_STORE` arm. Both tests and docs flagged this: phase 3 of the testbench kept
every store's source registers four or more instructions old *on purpose*, so the memory path
could be verified in isolation. `add x5,…` / `sw x5,…` back to back stored a stale value,
silently.

### A store's two operands have different hazard requirements

This is the organising fact of the whole tier, and it is unique to stores.

| operand | holds | consumed in | forwarding reaches it? |
|---|---|---|---|
| `rs1` | base address | **EX** (the ALU adds the offset) | only the ordinary EX-stage muxes |
| `rs2` | data to store | **MEM** (the array write) | EX-stage muxes *and* a MEM-stage path |

Every other instruction consumes both operands in EX. A store consumes its data one stage
later, and that one stage is worth a stall.

### Why `rs2` needs its own forwarding codes

`fb_mux_ip` drives `alu_operand_b` at `EX_Stage.sv:131`. For a store, `alu_operand_b` is the
**S-type immediate** — operand B was given to the offset precisely because `rs2` bypasses the
ALU. So emitting `EX_RESULT_SELECT` on `fb_mux` for a store would replace the offset with the
forwarded value and compute `rs1 + forwarded_data` instead of `rs1 + offset`.

`MEM_DATA_EX_SELECT` / `MEM_DATA_WB_SELECT` (already in `core_pkg.sv`, emitted and consumed
nowhere until now) exist to say *"forward this, but to `mem_wdata`, not to `alu_operand_b`."*
They match no arm in the operand-B mux, so they fall through its `default` and the immediate
survives. One select line, two consumers, disambiguated by the encoding.

### The design decision: MEM→MEM forwarding, not a stall

With EX-stage forwarding alone, a load producing a store's data is broken — and broken in a
*worse* way than before, because `MEM_DATA_EX_SELECT` confidently forwards `alu_result_op`,
which for a load is the **effective address**, not the loaded word.

```
lw  x5, 0(x1)     IF  ID  EX  MEM  WB
sw  x5, 0(x6)         IF  ID  EX   MEM
                                    ↑
                 store needs data here; load is in WB here
```

Two ways to fix it:

1. **Stall.** Add `rs2` to the load-use condition. One bubble on every `lw`/`sw` pair.
2. **MEM→MEM forward.** The load's data is on `fw_wb_data` in exactly the cycle the store is
   in MEM. Zero bubbles.

**We chose (2)**, for three reasons:

- **`lw` then `sw` is among the most common patterns in compiled code** — copying a word, a
  struct field, a spill/reload. A bubble there is paid constantly.
- **The stage the data is needed in is a property of the instruction, not an accident.** A
  store genuinely does not need its data until MEM. Stalling would be throwing away real
  slack that the pipeline structure hands you for free.
- **It is the honest LSU design.** A real load-store unit resolves store data late, because
  that is when the write happens.

The cost is a second mux and a comparison evaluated one stage later, which lengthens the
path `MEM/WB buffer → WB_Stage mux → writeback_data → MEM mux → DRAM.wdata_ip`, all inside
one cycle. Worth measuring once Vivado is in the loop (Phase B).

**The elegant part:** the MEM mux sits *downstream* of the EX mux, so when both fire the MEM
one wins. For an ALU producer at distance 1 both fire with identical values (harmless
redundancy); for a load producer they differ and the MEM mux **silently corrects the EX
mux's mistake**. No suppression logic was needed. As a side effect it also fixes a case
nobody built for: a producer whose write-back source is not the ALU (`READ_PC4`,
`READ_REGFILE`), where `EX_RESULT_SELECT` was always wrong.

### Where each piece lives, and why

- **The MEM-stage comparison went in `FWD_Control`,** as a continuous `assign` *outside* the
  `always @(*)` block. That block answers "what does the instruction in **EX** need?"; this
  asks about a different instruction in a different stage. Putting it inside the `case` would
  have been wrong functionally too, since `id_instr_opcode_ip` describes the EX instruction.
  Keeping all hazard detection in one module is the architectural rule: one unit decides,
  everyone else obeys.
- **The mux went in `Mem_Stage`,** not in `Core.sv`. Store data is LSU business. This also
  meant rerouting `DRAM.wdata_ip` off `ex_DRAM_wdata` and through the LSU — previously the
  store data bypassed the stage that owns it entirely.
- **No priority logic was needed** on the MEM comparison. When a store is in MEM, everything
  in MEM/WB is *older* than it — MEM/WB holds exactly the instruction immediately before. One
  candidate, nothing to rank.
- **One new pipeline register:** `rs2`'s *address* through the EX/MEM buffer. `FWD_Control`
  had `rs2` of the instruction in EX; the MEM check needs `rs2` of the instruction in MEM.
  The *opcode* needed no new register — `ex_lsu_en` and `ex_lsu_operator` are already EX/MEM
  outputs, so `lsu_en && operator ∈ {SB,SH,SW}` identifies a store in MEM exactly.

### `Stall_Control`: what MEM→MEM does *not* cover

Two cases still need bubbles, so 5a did not remove the need for a store arm:

- **Load producing the base address.** Consumed in EX, a stage before MEM→MEM can act.
  Unreachable by forwarding at any price.
- **Distance 3, either operand.** The store reads the register file in ID during the cycle WB
  writes it, and by the time the store reaches MEM the MEM/WB buffer holds an instruction two
  younger. No path reaches it.

So the `OPCODE_STORE` arm is a **hybrid**: `OPCODE_OPIMM`'s load-use test (`src1` only) plus
`OPCODE_OP`'s write-back test (`src1 || src2`). The two halves disagree about `rs2` on
purpose, and that disagreement is the entire content of the step.

**Note:** including `rs2` in the load-use test would leave all 53 checks green while
silently spending a cycle on every `lw`/`sw` pair. The test suite cannot police this. It is a
reasoning-only decision, which is an argument for capturing a cycle count before Phase C's
predictor work.

### The latent bug this tier made reachable (5c)

`Stall_Control`'s suppression terms meant *"don't stall, something younger will forward
this"* — but tested **addresses only**, with no write-enable check:

```systemverilog
&& (ID_src1_addr_ip !== EX_reg_dest_ip)      // no enable check
&& (ID_src1_addr_ip !== LSU_reg_dest_ip);    // no enable check
```

A destination register is an **address plus an enable**, and the address alone means
nothing. Tier 6a established that a store's garbage `rd` (= `imm[4:0]`) is harmless *as
data*, because `WB_regfile_write_valid` holds the port off. It was never harmless *as a
prediction*:

```asm
addi x31, x0, 0x777
sb   x1, 0x11F(x0)     # imm[4:0] = 31  →  rd field reads as x31
nop
add  x30, x31, x0      # distance 3
```

When the `ADD` is in ID, the `SB` is in MEM and `LSU_reg_dest_ip` is 31. The term saw
"something in MEM will write x31" and cancelled the stall. Nothing forwarded, because a store
writes nothing. The `ADD` read stale `x31`.

**Fixed by gating, not by zeroing `rd` during store decode.** Gating is four terms rather
than one line, but: it can only *add* stalls, never remove them, so a mistake costs cycles
instead of correctness — and **Tier 7's branches have the identical defect**, since B-type
puts `imm[4:1|11]` where `rd` sits. Six instructions walk into this trap next tier, and now
walk into a fixed version of it. Each term became a negated conjunction:

```systemverilog
&& !(ID_src1_addr_ip === EX_reg_dest_ip && EX_write_en)
```

The enable must sit **inside** the negation. `&& (addr !== dest) && EX_write_en` is the
tempting form and it is wrong: it makes any stall require EX to be writing, removing stalls
whenever EX holds a non-writing instruction.

### Bugs, in the order they happened

1. **`fb` chain overwrote the `fa` chain** instead of being added below it, so the store arm
   assigned `fa_mux_op` the `MEM_DATA_*` codes. Those match no arm in the operand-A mux, so
   `alu_operand_a` fell to `default` and kept the **stale** `rs1` — the base address stopped
   forwarding and the data never started.
2. **`src1`/`src2` mixed within one chain** (`src2_uses_ex` then `src1_uses_mem`). A single
   if/else chain must be about one register throughout or the EX-before-MEM priority is
   meaningless. Concretely: `lw x5,…` / `sw x6, 0(x5)` would forward the loaded value as the
   **store data**, overwriting `RF[x6]`. Invisible to a compiler — both are `[4:0]`.
3. **Missing `endcase`** on the new `mem_wdata` mux, which swallowed the `Flush_Control`
   instantiation as a case item. Same failure shape as 6a's `DRAM` nesting bug.
4. **`[31:0]`, then `[5:0]`, on a 5-bit register address.** Fourth and fifth appearance of
   *the declared width is where the bug hides*. Benign here only by luck — Verilog
   zero-extends the narrower side of a comparison.
5. **Selector assigned data:** `assign mem_wdata_mux_op = fw_wb_data_ip;`. `FWD_Control` has
   no 32-bit ports **by design** — it reads addresses and enables and emits selects. Same
   confusion as `REG_B` vs `regfile_b_out` and `S_IMMD` vs `S_IMM`.
6. **Stage mismatch inside one condition:** `store_in_mem && (ID_dest_rs2_ip === …)`. The
   first term describes the instruction in MEM, the second the instruction in EX. This is
   exactly the bug the new pipeline register exists to prevent. **Rule that catches it: every
   term in a hazard condition must name the same instruction** — say which stage you are
   asking about, then check that every signal comes from that stage's buffer.
7. **`MEM_WB_RegWrite_en` omitted** from the MEM-forward condition — the 5c bug class,
   reintroduced in new code while fixing it in old code.
8. **Vocabulary collision between the two hazard units.** `FWD_Control` names a stage by the
   buffer in front of it (`EX_MEM_dest_ip`); `Stall_Control` names it by the unit
   (`LSU_reg_dest_ip`). **Both are `ex_write_addr_reg_op` — the instruction in MEM.** Caused
   a reference to a nonexistent `MEM_wb_mux_ip`. When wiring across the two, check the *wire*
   name in `Core.sv`, not the port name.
9. **Stall arm stalled the wrong operand:** `rs2` in the load-use test instead of `rs1` —
   exactly inverted. `rs2` feels like "the operand a store is about," but hazard logic cares
   only **which stage consumes it**, and the later consumer is the easier one to satisfy.
10. **De Morgan error in the gating**, plus a stray semicolon mid-expression that orphaned
    the following `&&`.

### Verification: phases 4 and 5

Phase 4 (ALU producers) and phase 5 (load producers) were added, +10 checks → **53**.

Phase 4 was written **before** the forwarding worked and run as a negative control against a
scratch build with the `OPCODE_STORE` arm stripped out — all five failed with the exact
predicted stale values (`0x30` from phase 1's `SLLI`, `0x3FFFFFFC` from `SRLI`, and `0` where
a bad base put the write outside the 1 KB array). A test that passes on a broken core is
worthless; this proved discrimination rather than assuming it.

Phase 5 was deliberately written **before** 5b and 5c, so there were failing tests to fix
rather than passing ones to trust. It landed at 2 pass / 3 fail, each failure showing the
precise predicted value — `0x0000000e` (phase 1's `ORI` result, still in `x16`) and `0x0AA`
(the stale `x31`). Diagnosing from an exact expected-wrong value is far stronger evidence
than a generic mismatch.

`LD1fb` — `lw` immediately followed by `sw` of the loaded register — is the headline check:
it passes with **zero stalls**, and is the single case MEM→MEM forwarding exists for.

**Testbench trap found the hard way.** The `#94`/`#160`/`#260` delays do not gate execution —
the program runs continuously from reset, so **phase 4's instructions execute well before the
phase-2 and phase-3 checks fire**. The first attempt reused `x7`–`x10` and silently broke
four previously-passing store checks. Phases 4 and 5 now use register sets disjoint from
everything checked later (`x18`–`x29` and `x1`–`x4`/`x13`/`x15`–`x17`/`x30`–`x31`), with a
comment recording the constraint. Any future phase inherits it.

Phase 5 also needed a data word whose *value is an address* (`0x138` holds `0x00000124`), so
that a load can produce a store's base register.

### Waveform checks

Beyond the assertions, three signals were checked directly in the VCD, because a passing
suite could not distinguish correct new logic from inert new logic:

- `store_in_mem` toggles high **exactly 11 times** — the program contains exactly 11 stores.
- `mem_src2_reg_addr` tracks `fwd_src2_reg_addr` **exactly 2 ns behind on every transition** —
  a one-cycle delay at a 2 ns period, confirming the pass-through register and nothing else.
- `mem_wdata_mux_op` asserts for **exactly two single-cycle windows, 30 ns (15 instructions)
  apart** — the gap between the stores at PC 804 and PC 864, i.e. the only two cases in the
  whole program where a store's `rs2` producer is in WB while the store is in MEM. No
  spurious assertions.

### Known-unfixed

- **`fw_mem_alu_data`** is still commented out in `EX_Stage`'s port list — scaffolding for a
  different idea (forwarding MEM-stage data back into EX). Misleading next to the real
  store-data path; should be deleted.
- **An `x` on `fwd_src2_reg_addr` at t=528**, in the dead NOP region between phases 3 and 4,
  traced to `valid_instr_to_decode` going `x` at `ID_Stage.sv:362` — the IF stage handed
  decode an undefined word. Predates Tier 6. Harmless now (`===` against `x` is false, and
  `store_in_mem` must also be true), but an `x` in the instruction path will matter when
  Phase B strips `===` for synthesis.
- **`SB` still assigns a 32-bit RHS** to an 8-bit array element in `DRAM`. Truncates
  correctly; cosmetically inconsistent with `SH`/`SW`.
- **`reset` is unused** in both `FWD_Control` and `Stall_Control`.

---

## 2026-12-19 — Tier 6 part 1: the store datapath (SB, SH, SW)

**Added** store decode, the S-type immediate, and a write port on `DRAM`. Touched
`ID_Stage.sv`, `DRAM.sv`, `testbench/core_tb.sv`. 30 of ~37 RV32I done, 43 assertions
passing. **The hazard half of Tier 6 is deliberately not done yet** — see "what is still
missing" below.

### A store is the only instruction where a register operand skips the ALU

That single fact drives the whole design. A store needs *two* values delivered to MEM:

| Value | Source | Path |
|---|---|---|
| address = `rs1 + imm` | ALU | `alu_result` → `mem_addr_ip`, same as a load |
| data = `RF[rs2]` | register file, directly | a dedicated 32-bit channel, `mem_wdata` |

The ALU produces one output and it is busy computing the address, so the store data cannot
pass through it. Hence the separate channel, which the scaffold had already plumbed end to
end (`ID_Stage.mem_wdata` → `DRAM_wdata` → EX/MEM `_pt` buffer → `ex_DRAM_wdata` →
`DRAM.wdata_ip`) but never driven: it sat at its `32'bz` default.

Because operand B takes the S-type immediate, `regfile_b_out` is read every cycle and
otherwise unused for a store — so `mem_wdata = regfile_b_out` costs nothing. **The reason
the operand-B mux is free for the offset is exactly that `rs2` bypasses the ALU.**

### Stores narrow; loads widen

There is no sign/zero decision anywhere in the store path. `SB` takes `wdata_ip[7:0]` and
discards the rest, whatever it is. That is why there are three stores and five loads in
RV32, and why `funct3[2]` — the unsigned flag — is absent from the store encoding.

The inverse also holds and is the subtler half: a load must *fill* all 32 bits of its
destination, so something has to go in the upper bits. A store must *not* touch anything
beyond its width. On a byte array that makes byte write-enables free — you write the bytes
you want and simply never mention the others.

### Where the alignment check goes, and why it differs from loads

A check must sit **no later than the commit point**, and the commit point differs:

- **Load** — commit is the register write in WB. `DRAM` reading a wrong address changes no
  state, and `Mem_Stage` sits between the read and the commit, so it can substitute `32'hz`.
  The check lives there, next to the sign-extension logic it shares a `case` with.
- **Store** — commit is the array write in `DRAM` itself. Nothing downstream can undo it,
  so the check has to be at or before the write.

Put in `DRAM` for isolation: a RAM that refuses misaligned writes cannot be corrupted by a
bug elsewhere in the pipeline. The alternative — gating `Mem_Stage.data_addr_valid_op` —
is closer to a real LSU and is where this must move when exceptions arrive, since only the
pipeline can raise a precise trap. Both are defensible; this was the smaller change while
the load path was already working and tested.

### Bugs

1. **`$signed()` as a no-op, fourth appearance.** `logic [31:0] S_IMM` assigned a 12-bit
   concatenation zero-pads *at the assignment*, so `$signed(S_IMM)` later had nothing left
   to extend and `sw x5, -4(x1)` would have stored at `rs1 + 4092`. Fixed by narrowing the
   declaration to `logic [11:0]`, which makes the mux arm's `$signed()` a genuine 12→32
   widening. **The declared width is the bug's hiding place** — a `logic [31:0]` holding 12
   meaningful bits is exactly the ambiguity that let `SRA`, `LB`/`LH` and this one all
   survive review. Prior appearances: 2026-12-16 (`SRA`), 2026-12-18 (`LB`/`LH`).
2. **A `default` arm that wrote on every load.** The first `DRAM` write block had
   `default: data_RAM[...] <= 32'bz`. Loads are not among the three store arms, so every
   load fell into `default` and wrote high-Z at the address it had just read — the entire
   data region would have turned to `x`. This is the one place where omitting `default` is
   correct: a non-store must match nothing and do nothing.
3. **High-Z as a misalignment signal, in storage.** The misaligned arms initially assigned
   `8'hz`. High-Z is a *bus* concept meaning "not driving"; memory is storage, so assigning
   `z` **stores** it, permanently poisoning bytes the program never asked to touch. The
   store equivalent of "produce no value" is **perform no write** — no assignment executes
   at all. `Mem_Stage` returning `32'hz` for a misaligned load is fine by contrast, because
   that is a combinational output which is gone the next cycle.
4. **Zeroing the neighbouring bytes.** `SB` first wrote its byte and then cleared the other
   three, which defeats the entire point — a store to one variable would wipe its
   neighbours. Nothing needs writing to "clear" the rest.
5. **Array slicing.** `data_RAM[A+3 : A] <= wdata_ip` is not legal Verilog. `data_RAM` is an
   unpacked array of 8-bit vectors; you can part-select a *vector* but not a range of array
   *elements*. One statement per byte.
6. **`mem_addr_ip` in `DRAM`.** That is `Mem_Stage`'s port name; here it is `data_addr_ip`.

### Why the write must be clocked and the read need not

Combinational blocks have no notion of *when* — `always @(*)` re-executes on every input
change, including mid-cycle while the address settles. For a read each intermediate address
momentarily puts a wrong byte on a wire, which is harmless because the consumer latches at
the edge. For a write each intermediate address would be **written**, and a glitch into
storage is permanent. A clock edge is precisely the mechanism that says "sample after
everything has settled."

Secondary: with a combinational write and a combinational read on the same array, a
read-during-write depends on which `always` block the simulator evaluates first — a race
with no ordering guarantee, so the design could behave differently in Icarus and ModelSim.
Non-blocking assignments in a clocked block make it well defined.

Note for Phase B: a 1 KB array with an **asynchronous** read will synthesize to distributed
LUT RAM, not block RAM, because Artix-7 BRAM requires a registered read.

### Verification

Phase 3 of the testbench, at PC 600, running after the phase-2 checks so it can reuse
`x5`–`x12`. Six checks, each chosen so a plausible wrong implementation fails:

| Check | Expected | Fails if |
|---|---|---|
| `SW` round trip | `0x11223344` | wrong byte order → `0x44332211` (four distinct bytes) |
| `SB` into the Tier-5 word | `0x807F3444` | neighbouring bytes clobbered → `0x00000044` |
| `SB` at byte offset 2 | `0x80443444` | byte *select* wrong, not merely width |
| `SH` at offset 2 | `0x33443344` | halfword landed at the base instead of the upper half |
| misaligned `SH` at `0x91` | `0xAABBCCDD` unchanged | alignment guard missing |
| `sw x5, -16(x11)` | `0x11223344` | **S-immediate not sign-extended** — offset becomes +4080, the address leaves the 1 KB array, the write vanishes and the load returns 0 |

The last row is the direct regression test for bug 1.

Also confirmed incidentally: **store-then-load of the same address needs no memory
forwarding.** The store commits on the edge that ends its MEM cycle, which is the edge that
begins the load's MEM cycle, and the read is combinational — so the load sees the new value.
Three adjacent store/load pairs in the program exercise this.

### What is still missing

The test program keeps every store's source registers **four or more instructions old**,
because the hazard half of Tier 6 does not exist:

- `FWD_Control` has no `OPCODE_STORE` arm, so `add x5,…; sw x5,…` stores a stale value
  **silently**. `rs1` (address) and `rs2` (data) are both affected.
- `Stall_Control` has no `OPCODE_STORE` arm, so `lw x5,…; sw x5,…` stores garbage and the
  distance-3 write-back case is unprotected.
- `MEM_DATA_EX_SELECT` / `MEM_DATA_WB_SELECT` in `core_pkg.sv` and the unused
  `logic [31:0] mem_wdata` at `EX_Stage.sv:72` are scaffolding for the store-data forward
  mux that has not been built.

A real compiled program hits these constantly, since a store usually follows the
computation that produced its value. **The memory path is correct; the hazard handling is
not.**

### Also in this session

- `REG` → `REG_B` in `operand_b_mux` (3 sites). The existing `REG_A` names the ALU *port*,
  not the architectural register, so `REG_B` is the missing half rather than a new
  convention. `RS1`/`RS2` would be more ISA-faithful but touches more and muddies the
  port/field distinction the mux names are built around. All checks passed unchanged, which
  is the proof a pure rename is pure.
- Corrected the assertion count in the docs from 38 to **37** — the earlier figure counted
  the `ALL TESTS PASSED` summary line as a check.

### Known defects, still deliberately unfixed

- `S_IMM` is not in `ID_Stage`'s defaults block, so it infers a latch for non-store
  instructions. Harmless — `operand_b_select` is only `S_IMMD` in the same evaluation that
  assigns it — and `U_IMM`/`J_IMM` already behave this way. Synthesis cleanup.
- `default lsu_operator = SW` in the store `funct3` case makes illegal encodings decode as
  `SW`. No worse than the global `LW` default, but it is the same shape as the bug that hid
  the `LW`/`LB` mismatch for a whole tier.
- `SB` assigns a 32-bit RHS to an 8-bit array element, relying on implicit truncation.
- No range check on `data_addr + data_addr_ip`; an address past 1 KB is silently dropped.

---

## 2026-12-18 — Tier 5: sub-word loads (LB, LH, LBU, LHU)

**Added** the four remaining loads. Touched `ID_Stage.sv`, `DRAM.sv`, `Mem_Stage.sv`.
27 of ~37 RV32I done. 37 self-checking assertions, all passing.

**A latent bug found before writing anything.** The scaffold's load decode had exactly one
arm, `3'b000: lsu_operator = LB`. Per the spec that mapping is *correct* — but `LW` is
`funct3 = 010`, which matched nothing, fell through the case, and kept the default
`lsu_operator = LW` from the initialization block. So **the one load that worked did so by
accident, and the one explicitly decoded was broken**, because neither `DRAM` nor
`Mem_Stage` had an `LB` arm. Worth remembering as a pattern: a `case` whose default happens
to be a legal value will mask a missing arm indefinitely.

**The load `funct3` encoding is systematic** — low two bits are the width, the top bit is the
unsigned flag. `011` (`LD`) and `110` (`LWU`) are RV64-only and are left unmatched with a
comment saying why. `LD` can't exist in RV32 because a doubleword doesn't fit in a register;
`LWU` can't because a word *is* the full register width, so there is nothing above it to
extend. Unsigned variants only exist for widths narrower than XLEN.

**Division of labour between `DRAM` and `Mem_Stage`.** Picked one rule and held to it:
`DRAM` returns the sub-word **right-aligned with zeros above**, making no claim about
signedness; `Mem_Stage` is the only place extension is decided. Consequences:

- `LB`/`LBU` share one `DRAM` arm, `LH`/`LHU` share another — same address, same bytes.
  Five instructions collapse to three arms.
- `LBU`/`LHU` need no work at all in `Mem_Stage` — `DRAM` already zeroed the top.

The first attempt mixed strategies (`LB`/`LH` zero-filled in `DRAM`, `LBU`/`LHU` tried to
extend there), which is how the signedness ended up inverted — see bug 2.

### Bugs, in order

1. **Stray `end`** closing the `LH` arm in `DRAM.sv`. Compile error.

2. **`LBU`/`LHU` sign-extended instead of zero-extending.** `$signed(data_RAM[x])` on a
   `logic [7:0]` reinterprets it as signed, so assigning to 32 bits *sign*-extends: a byte of
   `0x80` became `0xFFFFFF80`. Exactly backwards for the `U` forms. `LHU` additionally
   re-read byte `A` instead of `A+1` and dumped it across `[31:8]`, conflating "the upper
   byte of the halfword" with "the fill above the halfword."

3. **`$signed()` as a no-op — the important one.** `Mem_Stage` had
   `load_mem_data_op = $signed(mem_data_ip)` for `LB`. Both sides are 32 bits, so there is
   **no width change and therefore no extension**; and `DRAM` had already zeroed bit 31, so
   the cast changed nothing. `LB` was byte-for-byte identical to `LBU`. Fix: narrow the
   right-hand side — `$signed(mem_data_ip[7:0])`, `$signed(mem_data_ip[15:0])` — so the
   assignment genuinely widens.

   **This is the third appearance of one rule:** signedness only has an effect at the moment
   a value changes width or feeds a signedness-aware operator. `SRA` failed because the
   *operand* wasn't signed (`>>>` on unsigned bits is a logical shift). `SLTU` worked because
   bare `<` on unsigned operands is already an unsigned compare. `LB` failed because there
   was no *width* to extend into. Once the bits sit in a 32-bit container with zeros on top,
   the information about where the original byte ended is gone, and no cast recovers it.

**Alignment.** `LW` keeps the existing `addr[1:0] == 00` check; `LH`/`LHU` check `addr[0]`
only; `LB`/`LBU` need no check. The rule is that an N-byte access must start at a multiple
of N, i.e. its low `log2(N)` bits must be zero — the same `log2(width)` relationship as the
5-bit shift amount. `addr[1]` is irrelevant for a halfword because either half of a word is
entirely inside one word. Misalignment drives `32'hz`, standing in for the load-address-
misaligned trap until exceptions exist.

**Testbench: two-phase checking.** Phase 1 (28 ALU/U-type results) is checked at t=101;
the load program then runs from PC 300 and **reuses x5–x14**. This was forced — 28 registers
were already spoken for and only three were free. Tiers 6 and 7 will need the same approach.
All load addressing is `x0`-relative (`lw x5, 0x40(x0)`), so no base register is consumed and
the test doesn't depend on an `addi` having worked first.

**Discriminators that make the test meaningful.** Memory holds `0x807F3412` at `0x40`, so:
`LB`@3 = `0xFFFFFF80` vs `LBU`@3 = `0x00000080`; `LH`@2 = `0xFFFF807F` vs `LHU`@2 =
`0x0000807F`; `LB`@1 = `0x00000034` to catch a wrong byte select. Bug 3 passed every other
row — only the two "must disagree" pairs exposed it.

**Known defects left alone** (synthesis cleanup, not Tier 5): the `DRAM` `default` arm
assigns a 32-bit literal to a 24-bit target and never assigns `[7:0]`; `load_data_op` is
unassigned when `data_req_ip` is low; `Mem_Stage`'s outer `case` still has no `default`, so
an unmatched operator holds the previous load's value; and that block uses blocking
assignments inside a clocked process.

---

## 2026-12-18 — Memory flipped to little-endian

**Changed** both memories from big-endian to little-endian, the RISC-V default. Done
deliberately *before* Tier 5, because sub-word load byte-selection depends on byte order —
flipping afterward would have meant rewriting the code about to be written.

**Scope was smaller than expected: two RTL sites.** `Instr_Mem.sv` (the fetch concatenation)
and `DRAM.sv` (the `LW` arm). Nothing in the pipeline proper is affected — the core only ever
handles assembled 32-bit words, so `ID_Stage`, `EX_Stage`, `ALU`, the buffers and all hazard
logic were untouched.

**The testbench was the real work.** 117 hand-written byte assignments, four per instruction.
Rather than reversing them by hand — 117 chances to introduce a typo nobody would find —
added a `write_instr(addr, word)` task and converted the program to 29 one-line calls, plus a
matching `write_data(addr, word)` for data memory. The file went from 336 to ~216 lines.

Two benefits beyond the flip itself:

1. **Byte order now lives in exactly three places** — the two memories and those tasks. A
   future change is a one-task edit.
2. **It removes a bug class.** Previously a mis-ordered byte in the test program looked like
   an RTL bug. Now the word written is the word a disassembler prints.

**The refactor verified itself.** Flipping endianness changes no program semantics — only the
byte layout in the array — so all 29 existing checks had to keep passing, and did. A failure
would have meant the flip was incomplete at one of the two RTL sites or in the task.

**Why bother.** `riscv-tests` and Spike both assume little-endian, so this is a hard
prerequisite for the planned differential testing, not a preference. It also removes an
asterisk from every "RV32I" claim.

Gotcha for later: the DRAM instance in `Core.sv` is named `MainMemory`, not `DataMemory` —
`write_data`'s hierarchical path depends on it.

---

## 2026-08-27 — Tier 4: U-type instructions (LUI, AUIPC)

**Added** `AUIPC` and `LUI`. Touched `ID_Stage.sv` and one enum in `core_pkg.sv`.

Both compute `operand_a + (imm << 12)` through the ALU and write back the ALU result. They
differ only in operand A: `AUIPC` uses the PC, `LUI` uses zero. Structurally they are the
same instruction.

**The U-type immediate is the only RISC-V immediate whose bits do not move.** The field is
literally named `imm[31:12]` in the spec: instruction bits `[31:12]` become result bits
`[31:12]`, low 12 zeroed. No reordering (unlike J), no sign extension (unlike I) — the sign
bit is already at bit 31. So `U_IMM` is a plain concatenation, far simpler than the `J_IMM`
line it sits beside.

**The LUI design decision.** The scaffold provides a `READ_REGFILE` writeback path fed by an
`id_uimmd_pt` → `ex_uimmd_pt` → `lsu_uimmd_pt` chain running through all four pipeline
buffers — clearly the original author's intent for `LUI`. Rejected it for two reasons:

1. The chain is dead. `id_uimmd_pt_op` is declared as a port and cleared on bubble, but is
   never assigned a value in the buffer's `else` branch.
2. **It breaks forwarding.** `FWD_Control` decides a producer writes a register purely by
   `wb_mux != NO_WRITEBACK`, then forwards `alu_result_op`. `READ_REGFILE` is not
   `NO_WRITEBACK`, so forwarding would enable — but `LUI` never entered the ALU, so
   `alu_operator` stays `ALU_NOP`, `alu_en` is 0, and the forwarded value is 0.
   `lui x5, 0x1` followed by `add x6, x5, x0` would silently yield 0.

Instead added a `ZERO` member to `operand_a_mux` plus one mux arm, and routed `LUI` through
the ALU like everything else. One enum value bought correct forwarding for free.

Deliberately did *not* reuse `OPA_NOP` (which drives `32'bz`) as the zero source: it is the
default for every unmatched instruction, so redefining it would change behaviour project-wide.

**The other trap: `pc_mux_inter`.** `AUIPC` was written using the `OPCODE_JAL` block as a
template, and that block sets `pc_mux_inter = ALU_RESULT`. Copying that line would have made
every `AUIPC` **jump to the address it computed and flush two instructions**, since
`Flush_Control` keys off exactly that signal. `AUIPC` writes an address to a register;
control flow continues normally. Left at the `NEXTPC` default.

**Bugs hit:**

1. `U_IMM = instr[31:12]` — a 20-bit value assigned to a 32-bit signal **zero-pads on the
   left**, landing the bits at `[19:0]`. Verilog does not shift a narrow value into position.
   Needed an explicit concatenation with 12 trailing zeros.
2. Forgot the `U_IMMD` arm in the operand-B mux. This **still compiles** — an incomplete
   `case` in a combinational block is legal and infers a latch — so `AUIPC` would have
   silently computed `PC + whatever operand B held last`.
3. `{instr[31:12], 12{1'b0}}` — the replication operator's braces are part of the operator,
   so it must be `{12{1'b0}}` nested inside the concatenation. (`12'b0` avoids the nesting.)
4. Enum declared `ZRO` in the package but referenced as `ZERO` in both use sites, plus
   `alu_operand_ex` for `alu_operand_a_ex`.

**Verification:** testbench extended from 21 to 28 checks. Discriminators:

- **Two `AUIPC`s with the same immediate at different PCs** (`0x58` and `0x5C`) must produce
  different results. This is the check that proves the PC is actually being added — an
  `AUIPC` that ignores the PC passes any test written at PC 0.
- `AUIPC`/`LUI` with the top immediate bit set, confirming placement at `[31:12]` and zeroed
  low bits.
- **`lui x27, 0x1` immediately followed by `add x28, x27, x0`.** The consumer is in the very
  next cycle, so the value can only arrive by EX/MEM bypass. This is precisely the case that
  fails under the rejected Path A, and it now documents the requirement.

23 of 37 instructions. Tiers 1–4 complete; everything remaining is datapath work.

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
