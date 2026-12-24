#!/usr/bin/env python
"""Measure this core's CPI on small programs and show where cycles are lost.

    python tests/cpi/cpi.py              run everything
    python tests/cpi/cpi.py fib sieve    run some

The cal_* programs have cycle counts worked out by hand. If one is off, the
measurement is wrong and no other number should be trusted.
Tools and paths come from tests/riscv/run.py; riscv-tests itself is not needed.
"""
import os, re, sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "riscv"))
import run as rv

BUILD = os.path.join(rv.BUILD, "cpi")
SOURCES = [s.replace("tests/riscv/riscv_tb.sv", "tests/cpi/cpi_tb.sv") for s in rv.SOURCES]
LOSSES = ("loaduse", "writeback", "branch", "jump")

def fields(text): return {k: int(v) for k, v in re.findall(r"(\w+)=(-?\d+)", text)}

def one(name):
    src = os.path.join(HERE, name + ".s")
    out = lambda ext: os.path.join(BUILD, name + ext)
    with open(src) as f: expect = fields(re.search(r"# expect (.*)", f.read()).group(1))
    rv.run([rv.tool(rv.PRE + "as"), "-march=rv32i", "-mabi=ilp32", src, "-o", out(".o")])
    rv.run([rv.tool(rv.PRE + "ld"), "-m", "elf32lriscv", "--no-relax", "-e", "0",
            "-T", os.path.join(rv.HERE, "link.ld"), out(".o"), "-o", out(".elf")])
    rv.run([rv.tool(rv.PRE + "objcopy"), "-O", "binary", out(".elf"), out(".bin")])
    with open(out(".bin"), "rb") as f: data = f.read()
    with open(out(".hex"), "w") as f: f.write("\n".join("%02x" % b for b in data) + "\n")
    syms = {l.split()[2]: l.split()[0] for l in rv.run([rv.tool(rv.PRE + "nm"), out(".elf")]).splitlines()}
    log = rv.run(["vvp", "cpi_tb.vvp", "+hex=" + name + ".hex",
                  "+start=" + syms["bench_start"], "+stop=" + syms["bench_end"]], cwd=BUILD)
    m = re.search(r"^RESULT (.*)$", log, re.M)
    if not m: return name, None, ["no result: " + log.strip()[-200:]]
    r = fields(m.group(1))
    bad = ["%s is %s, expected %d" % (k, r.get(k), v) for k, v in expect.items() if r.get(k) != v]
    if r["unexplained"]: bad.append("%d unexplained bubbles" % r["unexplained"])
    if r["instrs"] + sum(r[k] for k in LOSSES) + r["unexplained"] != r["cycles"]:
        bad.append("the counts do not add up to the cycles")
    return name, r, bad

def ratio(part, whole): return "%d/%d" % (part, whole) if whole else "-"

def row(name, r):
    n = float(r["instrs"])
    return "  %-13s %6d %7d  %5.3f   " % (name, r["instrs"], r["cycles"], r["cycles"] / n) \
        + " ".join("%9.3f" % (r[k] / n) for k in LOSSES) \
        + "   %11s %11s" % (ratio(r["wrong"], r["branches"]), ratio(r["jwrong"], r["jumps"]))

def main():
    os.makedirs(BUILD, exist_ok=True)
    every = sorted(f[:-2] for f in os.listdir(HERE) if f.endswith(".s"))
    names = sys.argv[1:] or every
    unknown = [n for n in names if n not in every]
    if unknown: sys.exit("unknown program: " + ", ".join(unknown))
    log = rv.run(["iverilog", "-g2012", "-I", "include", "-s", "cpi_tb",
                  "-o", os.path.join(BUILD, "cpi_tb.vvp")] + SOURCES, cwd=rv.ROOT)
    for line in log.splitlines():
        if "sorry:" not in line: print(line)
    with ThreadPoolExecutor(max(1, min(6, (os.cpu_count() or 2) // 2))) as pool:
        results = list(pool.map(one, names))

    cal   = [x for x in results if x[0].startswith("cal_")]
    bench = [x for x in results if not x[0].startswith("cal_")]
    for name, r, bad in cal: print("  %-13s %s" % (name, "FAIL" if bad else "PASS"))
    if bench:
        print("\n  %-13s %6s %7s  %5s   %s" % ("", "", "", "", "cycles lost per instruction to"))
        print("  %-13s %6s %7s  %5s   %9s %9s %9s %9s   %11s %11s" % (
            "program", "instrs", "cycles", "CPI", "load-use", "writeback", "branch", "jump", "br. wrong", "jump wrong"))
        good = [r for _, r, bad in bench if not bad]
        for name, r, bad in bench: print(row(name, r) if not bad else "  %-13s FAIL" % name)
        if len(good) > 1: print(row("all", {k: sum(r[k] for r in good) for k in good[0]}))
    failed = [x for x in results if x[2]]
    for name, _, bad in failed: print("\n%s: %s" % (name, "; ".join(bad)))
    sys.exit(1 if failed else 0)

if __name__ == "__main__": main()
