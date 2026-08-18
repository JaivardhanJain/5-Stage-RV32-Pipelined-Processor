import sys, re

def parse(path):
    code2name = {}
    scope = []
    with open(path, encoding='utf-8', errors='replace') as f:
        lines = f.readlines()
    i = 0
    # header
    while i < len(lines):
        ln = lines[i].rstrip('\n')
        t = ln.strip()
        if t.startswith('$scope'):
            parts = t.split()
            # $scope <type> <name> $end
            scope.append(parts[2])
        elif t.startswith('$upscope'):
            if scope: scope.pop()
        elif t.startswith('$var'):
            parts = t.split()
            # $var <type> <size> <code> <name...> $end
            code = parts[3]
            name = parts[4]
            full = '.'.join(scope + [name])
            code2name[code] = full
        elif t.startswith('$enddefinitions'):
            i += 1
            break
        i += 1
    # value changes
    time = 0
    values = {}
    history = []  # (time, code, val)
    for ln in lines[i:]:
        s = ln.strip()
        if not s: continue
        if s[0] == '#':
            time = int(s[1:])
        elif s[0] in 'bB':
            parts = s.split()
            val = parts[0][1:]
            code = parts[1]
            values[code] = (time, val)
            history.append((time, code, val))
        elif s[0] in '01xzXZ':
            val = s[0]
            code = s[1:]
            values[code] = (time, val)
            history.append((time, code, val))
    return code2name, values, history

def b2i(v):
    try:
        return int(v, 2)
    except:
        return None

def reg_num(name):
    m = re.search(r'RF\[(\d+)\]', name)
    return int(m.group(1)) if m else None

path = sys.argv[1]
code2name, values, history = parse(path)

# find codes for registers (data_op) and key signals
reg_code = {}
stall_code = flush_code = cyc_code = pc_code = None
for code, name in code2name.items():
    n = reg_num(name)
    if n is not None and name.endswith('data_op'):
        reg_code[n] = code
    if name.endswith('.stall') or name.endswith('stall_op'):
        stall_code = stall_code or code
    if name.endswith('flush_en') and 'core_proc.flush_en' in name.replace('.', '.'):
        flush_code = code
    if name.endswith('flush_en') and flush_code is None:
        flush_code = code
    if name.endswith('cycle_count'):
        cyc_code = code
    if name.endswith('if_instr_pc_addr'):
        pc_code = code

# final register values
print("=== FINAL REGISTER VALUES ===")
for n in sorted(reg_code):
    code = reg_code[n]
    if code in values:
        t, v = values[code]
        iv = b2i(v)
        if iv is not None and iv != 0:
            print(f"x{n} = {iv}  (0x{iv:x})")

# timeline of stall/flush changes
print("\n=== STALL / FLUSH CHANGES (time:value) ===")
for (t, code, val) in history:
    if code == stall_code:
        print(f"t={t} stall={val}")
    elif code == flush_code:
        print(f"t={t} flush={val}")

# register write timeline
print("\n=== REGISTER WRITES (time x# = value) ===")
revreg = {c: n for n, c in reg_code.items()}
for (t, code, val) in history:
    if code in revreg:
        iv = b2i(val)
        print(f"t={t} x{revreg[code]} = {iv}")
