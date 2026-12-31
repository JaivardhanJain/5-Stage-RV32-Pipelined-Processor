#!/usr/bin/env python
"""Test the SoC, its UART and the C firmware.

    python tests/soc/run.py              run every test
    python tests/soc/run.py hello        run only the tests named (see TESTS below)
    python tests/soc/run.py hello vcd    also save the waveforms

Tools and paths come from tests/riscv/run.py; riscv-tests itself is not needed.
"""
import importlib.util, os, re, sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
# Loaded by path, because this file is called run.py too
spec = importlib.util.spec_from_file_location("rv", os.path.join(os.path.dirname(HERE), "riscv", "run.py"))
rv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rv)

spec = importlib.util.spec_from_file_location("fw", os.path.join(rv.ROOT, "firmware", "build.py"))
fw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fw)

BUILD   = os.path.join(rv.BUILD, "soc")
DESIGN  = [s for s in rv.SOURCES if s != "tests/riscv/riscv_tb.sv"] + \
    ["SoC/%s.sv" % m for m in "decoder led timer uart_tx uart_rx uart soc_top".split()]

# name: (testbench, the program it runs on the core, if any)
TESTS = {
    "leds":    ("soc_tb",     "leds.s"),        # every device, then the LEDs copy the switches
    "hello":   ("hello_tb",   "hello.s"),       # prints "hello", then echoes what it receives
    "firmware": ("hello_tb",  "firmware"),      # the same, for the C program in firmware/
    "uart":    ("uart_tb",    None),            # the UART's registers, against a model
    "uart_tx": ("uart_tx_tb", None),            # the transmitter alone
    "uart_rx": ("uart_rx_tb", None),            # the receiver alone, with a faulty sender
}

def assemble(program, build=BUILD):
    """Build a program and return the name of its hex file in the build folder."""
    name = os.path.splitext(os.path.basename(program))[0]
    out = lambda ext: os.path.join(build, name + ext)
    rv.run([rv.tool(rv.PRE + "as"), "-march=rv32im", "-mabi=ilp32", os.path.join(HERE, program), "-o", out(".o")])
    rv.run([rv.tool(rv.PRE + "ld"), "-m", "elf32lriscv", "--no-relax",
            "-T", os.path.join(rv.HERE, "link.ld"), out(".o"), "-o", out(".elf")])
    rv.run([rv.tool(rv.PRE + "objcopy"), "-O", "binary", out(".elf"), out(".bin")])
    with open(out(".bin"), "rb") as f: data = f.read()
    with open(out(".hex"), "w") as f: f.write("\n".join("%02x" % b for b in data) + "\n")
    return name + ".hex"

def test(name, vcd):
    """Run one test. Returns (lines to print, passed)."""
    tb, program = TESTS[name]
    lines = []
    out = os.path.join(BUILD, name)             # a folder each, because they run at the same time
    os.makedirs(out, exist_ok=True)
    args, options = [], []
    if program == "firmware":
        args, options = ["+hex=" + fw.build(out)], ["-P", tb + ".FIRMWARE=1"]
    elif program: args = ["+hex=" + assemble(program, out)]
    log = rv.run(["iverilog", "-g2012", "-I", "include", "-s", tb, "-o", os.path.join(out, tb + ".vvp")]
                 + options + DESIGN + ["testbench/%s.sv" % tb], cwd=rv.ROOT)
    lines += [l for l in log.splitlines() if "sorry:" not in l]
    log = rv.run(["vvp", tb + ".vvp"] + args + (["+vcd"] if vcd else []), cwd=out)
    fails = re.findall(r"^(?:FAIL|ERROR).*$", log, re.M)
    lines += ["  " + l for l in fails[:20]]
    m = re.search(r"^RESULT checks=(\d+) errors=(\d+)$", log, re.M)
    if not m:                                   # never count this as a pass
        return lines + ["%-9s no result: %s" % (name, log.strip()[-200:])], False
    if vcd: lines.append("  waveforms: " + os.path.join(out, tb + ".vcd"))
    checks, errors = int(m.group(1)), int(m.group(2))
    lines.append("%-9s %d passed, %d failed" % (name, checks - errors, errors))
    return lines, checks > 0 and not errors and not fails

def main():
    names = sys.argv[1:]
    vcd = "vcd" in names
    names = [n for n in names if n != "vcd"]
    if any(n not in TESTS for n in names) or (vcd and not names):
        sys.exit("usage: run.py [%s ...] [vcd]   (vcd needs a test name)" % "|".join(TESTS))
    os.makedirs(BUILD, exist_ok=True)
    with ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda n: test(n, vcd), names or list(TESTS)))
    for lines, _ in results: print("\n".join(lines))
    sys.exit(0 if all(ok for _, ok in results) else 1)

if __name__ == "__main__": main()
