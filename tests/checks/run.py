#!/usr/bin/env python
"""Run the assertions and functional coverage in Vivado's simulator.

    python tests/checks/run.py           run everything
    python tests/checks/run.py bins      also list every coverage bin and how often it was hit

The rules and the coverage are in testbench/core_checks.sv and testbench/soc_checks.sv. They are
attached to the design while the usual testbenches run. A broken rule or a failed testbench is a
failure. A coverage bin that no test reached is only reported: it means a missing test, not a bug.

Vivado is needed because Icarus supports neither. Set VIVADO_BIN if it is not found.
"""
import glob, importlib.util, os, re, shutil, subprocess, sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
# Loaded by path, because that file is called run.py too. It builds the programs
spec = importlib.util.spec_from_file_location("soc", os.path.join(os.path.dirname(HERE), "soc", "run.py"))
soc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(soc)
rv = soc.rv

BUILD  = os.path.join(rv.BUILD, "checks")
VIVADO = os.environ.get("VIVADO_BIN") or (sorted(glob.glob("C:/Xilinx/Vivado/*/bin")) or [""])[-1]
CHECKS = ["testbench/core_checks.sv", "testbench/soc_checks.sv"]

# testbench: (its file, the program it runs, if any)
RUNS = {
    "Core_tb":    ("testbench/core_tb.sv",    None),
    "riscv_tb":   ("tests/riscv/riscv_tb.sv", os.path.join(HERE, "hazards.s")),
    "soc_tb":     ("testbench/soc_tb.sv",     os.path.join(soc.HERE, "leds.s")),
    "hello_tb":   ("testbench/hello_tb.sv",   os.path.join(soc.HERE, "hello.s")),
    "uart_tb":    ("testbench/uart_tb.sv",    None),
    "uart_tx_tb": ("testbench/uart_tx_tb.sv", None),
    "uart_rx_tb": ("testbench/uart_rx_tb.sv", None),
}
PASSED = r"^(PASS cycles=\d+|RESULT checks=[1-9]\d* errors=0|ALL TESTS PASSED)$"

def vivado(tool, *args):
    r = subprocess.run([os.path.join(VIVADO, tool + ".bat")] + list(args), cwd=BUILD, timeout=300,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
    errors = [l for l in r.stdout.splitlines() if l.startswith("ERROR")]
    if r.returncode or errors: raise RuntimeError("%s: %s" % (tool, "\n".join(errors) or r.stdout[-500:]))
    return r.stdout

def run(tb):
    """Run one testbench. Returns (name, did it pass, its log)."""
    program = RUNS[tb][1]
    options = "-R -cov_db_dir cov -cov_db_name %s\n" % tb
    if program: options += "-testplusarg hex=%s\n" % soc.assemble(program, BUILD)
    # A file, because the Windows command line would split hex=... at the =
    with open(os.path.join(BUILD, tb + ".opt"), "w") as f: f.write(options)
    try:
        vivado("xelab", tb, "-s", tb, "-timescale", "1ns/1ns", "-log", tb + "_elab.log")
        log = vivado("xsim", tb, "-f", tb + ".opt", "-log", tb + ".log")
    except (RuntimeError, subprocess.TimeoutExpired) as e:
        return tb, False, str(e)
    return tb, bool(re.search(PASSED, log, re.M)), log

def coverage():
    """Read the report into {(covergroup, coverpoint, bin): hits}, added up over all the runs."""
    vivado("xcrg", "-dir", "cov", *[a for tb in RUNS for a in ("-db_name", tb)],
           "-report_format", "text", "-report_dir", "report")
    bins, point = Counter(), None
    with open(os.path.join(BUILD, "report", "xcrg_report.txt")) as f:
        for line in f:
            m = re.match(r"\s*Cover Point Table for Inst : (\w+), Variable :, (\w+)", line)
            if m: point = (m.group(1).replace("cov_", "", 1), m.group(2))
            m = re.match(r"\s+(\w+)\s*,(\d+)\s*,\d+\s*,\s*$", line)
            if m and point: bins[point + (m.group(1),)] += int(m.group(2))
    return bins

def main():
    if sys.argv[1:] not in ([], ["bins"]): sys.exit("usage: run.py [bins]")
    if not os.path.isdir(VIVADO): sys.exit("Vivado not found: set VIVADO_BIN to its bin folder")
    shutil.rmtree(BUILD, ignore_errors=True)        # old coverage must not count
    os.makedirs(BUILD, exist_ok=True)
    files = soc.DESIGN + [r[0] for r in RUNS.values()] + CHECKS
    root = os.path.abspath(rv.ROOT).replace("\\", "/")
    with open(os.path.join(BUILD, "files.f"), "w") as f:
        f.write("\n".join('"%s/%s"' % (root, s) for s in files))
    vivado("xvlog", "-sv", "-i", root + "/include", "-f", "files.f")
    with ThreadPoolExecutor(4) as pool: results = list(pool.map(run, RUNS))

    bad = False
    for tb, passed, log in results:
        broken = Counter(re.findall(r"^Error: RULE (\w+)", log, re.M))
        bad = bad or bool(broken) or not passed
        print("%-11s %s" % (tb, "passed" if passed else "FAILED"))
        if not passed: print("    " + "\n    ".join([l for l in log.splitlines() if l.strip()][-4:]))
        for name, n in broken.items(): print("    broken rule: %s (%d times)" % (name, n))
    if any(not os.path.isdir(os.path.join(BUILD, "cov", "xsim.covdb", tb)) for tb in RUNS):
        sys.exit("some runs left no coverage, so there is no report")

    bins = coverage()
    print("\ncoverage")
    for group in sorted({k[0] for k in bins}):
        mine = {k: n for k, n in bins.items() if k[0] == group}
        print("  %-11s %3d of %3d bins" % (group, sum(n > 0 for n in mine.values()), len(mine)))
        for k, n in mine.items():
            if "bins" in sys.argv or n == 0: print("      %-30s %s" % (k[1] + "." + k[2], n or "never"))
    rules = sum(len(re.findall(r"^\s*`RULE\(", open(os.path.join(rv.ROOT, c)).read(), re.M)) for c in CHECKS)
    print("\n%d rules, %s. %d of %d bins covered" %
          (rules, "SOME BROKEN OR A TEST FAILED" if bad else "none broken", sum(n > 0 for n in bins.values()), len(bins)))
    sys.exit(1 if bad else 0)

if __name__ == "__main__": main()
