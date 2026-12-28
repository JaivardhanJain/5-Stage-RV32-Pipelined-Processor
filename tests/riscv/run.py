#!/usr/bin/env python
"""Build and run the official riscv-tests rv32ui and rv32um programs on this core.

    python tests/riscv/run.py            run everything
    python tests/riscv/run.py add jalr   run some

Needs iverilog, a host gcc (only as a preprocessor), RISC-V binutils and
third_party/riscv-tests. Set RISCV_BIN if the tools are not found.
"""
import os, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

HERE  = os.path.dirname(os.path.abspath(__file__))
ROOT  = os.environ.get("RTL_ROOT", os.path.dirname(os.path.dirname(HERE)))
SUITE = os.path.join(os.path.dirname(os.path.dirname(HERE)), "third_party", "riscv-tests", "isa")
BUILD = os.environ.get("RISCV_BUILD", os.path.join(HERE, "build"))
BIN   = os.environ.get("RISCV_BIN", "C:/msys64/ucrt64/bin")
PRE   = "riscv64-unknown-elf-"
ENV   = dict(os.environ, PATH=BIN + os.pathsep + os.environ["PATH"])

SKIP = {
    "fence_i": "FENCE.I deferred; needs stores visible to instruction fetch",
    "ma_data": "misaligned loads and stores are not supported",
}
SOURCES = """include/core_pkg.sv tests/riscv/riscv_tb.sv Core.sv Fetch.sv Instr_Mem.sv
    IF_Stage.sv ID_Stage.sv Stall_Control.sv ALU.sv EX_Stage.sv FWD_Control.sv DRAM.sv
    DFlipFlop.sv Register_File.sv Mem_Stage.sv WB_Stage.sv Flush_Control.sv Comparator.sv
    Branch_Predictor.sv Divider.sv""".split()
# Each suite may only use what it needs, so the assembler rejects anything else.
SUITES = {"rv32ui": "rv32i", "rv32um": "rv32im"}

def tool(name):
    for ext in (".exe", ""):
        p = os.path.join(BIN, name + ext)
        if os.path.exists(p): return p
    return shutil.which(name) or sys.exit("not found: " + name)

def run(cmd, cwd=None):
    r = subprocess.run(cmd, cwd=cwd, env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       universal_newlines=True, timeout=120)
    if r.returncode: raise RuntimeError("%s\n%s" % (os.path.basename(cmd[0]), r.stdout.strip()))
    return r.stdout

def tests():
    """Every program's name, and the suite it belongs to."""
    return {f[:-2]: s for s in SUITES for f in os.listdir(os.path.join(SUITE, s)) if f.endswith(".S")}

def one(name):
    suite = tests()[name]
    out = lambda ext: os.path.join(BUILD, name + ext)
    try:
        run([tool("gcc"), "-E", "-P", "-undef", "-nostdinc", "-x", "assembler-with-cpp",
             "-D__riscv_xlen=32", "-D__ASSEMBLY__=1", "-I", HERE,
             "-I", os.path.join(SUITE, "macros", "scalar"),
             os.path.join(SUITE, suite, name + ".S"), "-o", out(".s")])
        run([tool(PRE + "as"), "-march=" + SUITES[suite], "-mabi=ilp32", out(".s"), "-o", out(".o")])
        run([tool(PRE + "ld"), "-m", "elf32lriscv", "--no-relax", "-T", os.path.join(HERE, "link.ld"),
             out(".o"), "-o", out(".elf")])
        run([tool(PRE + "objcopy"), "-O", "binary", out(".elf"), out(".bin")])
        with open(out(".bin"), "rb") as f: data = f.read()
        with open(out(".hex"), "w") as f: f.write("\n".join("%02x" % b for b in data) + "\n")
        log = run(["vvp", "riscv_tb.vvp", "+hex=" + name + ".hex"], cwd=BUILD)
    except (RuntimeError, subprocess.TimeoutExpired) as e:
        return name, "ERROR " + str(e)
    m = re.search(r"^(PASS|FAIL|TIMEOUT|ERROR).*$", log, re.M)
    return name, m.group(0) if m else "ERROR no result: " + log.strip()[-200:]

def main():
    if not os.path.isdir(SUITE): sys.exit("missing " + SUITE)
    os.makedirs(BUILD, exist_ok=True)
    suite_of = tests()
    every = sorted(suite_of, key=lambda n: (suite_of[n], n))
    names = sys.argv[1:] or [n for n in every if n not in SKIP]
    unknown = [n for n in names if n not in every]
    if unknown: sys.exit("unknown test: " + ", ".join(unknown))
    out = run(["iverilog", "-g2012", "-I", "include", "-s", "riscv_tb",
               "-o", os.path.join(BUILD, "riscv_tb.vvp")] + SOURCES, cwd=ROOT)
    for line in out.splitlines():
        if "sorry:" not in line: print(line)
    with ThreadPoolExecutor(max(1, min(6, (os.cpu_count() or 2) // 2))) as pool:
        results = list(pool.map(one, names))
    for name, r in results: print("  %-8s %s" % (name, r))
    bad = [n for n, r in results if not r.startswith("PASS")]
    if not sys.argv[1:]:
        for n in sorted(SKIP): print("  %-8s SKIP %s" % (n, SKIP[n]))
    print("%d passed, %d failed" % (len(results) - len(bad), len(bad)))
    sys.exit(1 if bad else 0)

if __name__ == "__main__": main()
