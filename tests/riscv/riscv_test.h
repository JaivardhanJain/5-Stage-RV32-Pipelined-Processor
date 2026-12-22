// Minimal riscv-tests environment for this core.
//
// The official environment sets up CSRs and a trap handler and finishes with
// ECALL. This core has none of those, so this header replaces it. Only the
// start and finish of each program change; the test cases are untouched.
//
// Result protocol (same encoding as the official "tohost"):
//    pass: store 1                       to TOHOST
//    fail: store (test number << 1) | 1  to TOHOST
// riscv_tb.sv watches for that store.

#ifndef _ENV_PIPELINE_H
#define _ENV_PIPELINE_H

#define TOHOST 0x10000           // must match riscv_tb.sv; past the end of memory
#define TESTNUM gp

#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U .macro init; .endm

#define RVTEST_CODE_BEGIN                                               \
        .section .text.init;                                            \
        .globl _start;                                                  \
_start: nop;                                                            \
        nop;                                                            \
        li TESTNUM, 0;                                                  \
        init;

#define RVTEST_CODE_END

#define RVTEST_PASS                                                     \
        li TESTNUM, 1;                                                  \
        li t5, TOHOST;                                                  \
        sw TESTNUM, 0(t5);                                              \
1:      j 1b;

#define RVTEST_FAIL                                                     \
        slli TESTNUM, TESTNUM, 1;                                       \
        ori  TESTNUM, TESTNUM, 1;                                       \
        li t5, TOHOST;                                                  \
        sw TESTNUM, 0(t5);                                              \
1:      j 1b;

#define EXTRA_DATA
#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature;   end_signature:

#endif
