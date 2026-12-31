#!/usr/bin/env python
"""Build the C firmware.

    python firmware/build.py

Compiles start.s and every .c file in this folder into one program. The results are in
firmware/build:
    firmware.hex    one byte per line, for $readmemh
    firmware.lst    the program as assembly, to read or debug
    firmware.elf    the program with its symbols

Needs the RISC-V gcc. Set RISCV_BIN if it is not found.
"""
import glob, importlib.util, os

HERE = os.path.dirname(os.path.abspath(__file__))
# The tool paths come from tests/riscv/run.py, like those of the other scripts
spec = importlib.util.spec_from_file_location("rv", os.path.join(os.path.dirname(HERE), "tests", "riscv", "run.py"))
rv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rv)

FLAGS = ["-march=rv32im", "-mabi=ilp32",        # the instructions this core has
         "-O2", "-Wall", "-Wextra", "-Werror",
         "-ffreestanding", "-nostdlib",         # no operating system and no C library
         "-Wl,--no-warn-rwx-segments"]          # code and data share one RAM on purpose

def build(out_dir):
    """Build the firmware into out_dir and return the name of its hex file."""
    os.makedirs(out_dir, exist_ok=True)
    out = lambda ext: os.path.join(out_dir, "firmware" + ext)
    sources = [os.path.join(HERE, "start.s")] + sorted(glob.glob(os.path.join(HERE, "*.c")))
    # libgcc has the few helpers gcc may call by itself, such as 64-bit division
    rv.run([rv.tool(rv.PRE + "gcc")] + FLAGS + ["-T", os.path.join(HERE, "link.ld")]
           + sources + ["-lgcc", "-o", out(".elf")])
    rv.run([rv.tool(rv.PRE + "objcopy"), "-O", "binary", out(".elf"), out(".bin")])
    with open(out(".lst"), "w") as f: f.write(rv.run([rv.tool(rv.PRE + "objdump"), "-d", out(".elf")]))
    with open(out(".bin"), "rb") as f: data = f.read()
    with open(out(".hex"), "w") as f: f.write("\n".join("%02x" % b for b in data) + "\n")
    return "firmware.hex"

if __name__ == "__main__":
    folder = os.path.join(HERE, "build")
    build(folder)
    print("%d bytes, in %s" % (os.path.getsize(os.path.join(folder, "firmware.bin")), folder))
