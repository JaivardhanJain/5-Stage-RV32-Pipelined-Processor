#!/usr/bin/env python
"""Run tests/soc/leds.s on the whole SoC and check it with testbench/soc_tb.sv.

    python tests/soc/run.py          run it
    python tests/soc/run.py vcd      also save the waveforms

Tools and paths come from tests/riscv/run.py; riscv-tests itself is not needed.
"""
import importlib.util, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
# Loaded by path, because this file is called run.py too
spec = importlib.util.spec_from_file_location("rv", os.path.join(os.path.dirname(HERE), "riscv", "run.py"))
rv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rv)

BUILD   = os.path.join(rv.BUILD, "soc")
SOURCES = [s.replace("tests/riscv/riscv_tb.sv", "testbench/soc_tb.sv") for s in rv.SOURCES] + \
    "SoC/decoder.sv SoC/led.sv SoC/timer.sv SoC/soc_top.sv".split()

def main():
    if sys.argv[1:] not in ([], ["vcd"]): sys.exit("usage: run.py [vcd]")
    os.makedirs(BUILD, exist_ok=True)
    out = lambda ext: os.path.join(BUILD, "leds" + ext)
    rv.run([rv.tool(rv.PRE + "as"), "-march=rv32im", "-mabi=ilp32", os.path.join(HERE, "leds.s"), "-o", out(".o")])
    rv.run([rv.tool(rv.PRE + "ld"), "-m", "elf32lriscv", "--no-relax",
            "-T", os.path.join(rv.HERE, "link.ld"), out(".o"), "-o", out(".elf")])
    rv.run([rv.tool(rv.PRE + "objcopy"), "-O", "binary", out(".elf"), out(".bin")])
    with open(out(".bin"), "rb") as f: data = f.read()
    with open(out(".hex"), "w") as f: f.write("\n".join("%02x" % b for b in data) + "\n")

    log = rv.run(["iverilog", "-g2012", "-I", "include", "-s", "soc_tb",
                  "-o", os.path.join(BUILD, "soc_tb.vvp")] + SOURCES, cwd=rv.ROOT)
    for line in log.splitlines():
        if "sorry:" not in line: print(line)
    log = rv.run(["vvp", "soc_tb.vvp", "+hex=leds.hex"] + ["+" + a for a in sys.argv[1:]], cwd=BUILD)
    fails = re.findall(r"^(?:FAIL|ERROR).*$", log, re.M)
    for line in fails[:20]: print("  " + line)
    m = re.search(r"^RESULT checks=(\d+) errors=(\d+)$", log, re.M)
    if not m: sys.exit("no result: " + log.strip()[-200:])      # never count this as a pass
    if sys.argv[1:]: print("  waveforms: " + os.path.join(BUILD, "soc_tb.vcd"))
    checks, errors = int(m.group(1)), int(m.group(2))
    print("%d passed, %d failed" % (checks - errors, errors))
    sys.exit(1 if errors or fails else 0)

if __name__ == "__main__": main()
