import sys

def parse(path, targets):
    code2names = {}
    scope = []
    with open(path, encoding='utf-8', errors='replace') as f:
        lines = f.readlines()
    i = 0
    while i < len(lines):
        t = lines[i].strip()
        if t.startswith('$scope'):
            scope.append(t.split()[2])
        elif t.startswith('$upscope'):
            if scope: scope.pop()
        elif t.startswith('$var'):
            p = t.split()
            code, name = p[3], p[4]
            full = '.'.join(scope + [name])
            code2names.setdefault(code, []).append(full)
        elif t.startswith('$enddefinitions'):
            i += 1; break
        i += 1
    # map code -> chosen target label if any of its names matches
    code2tg = {}
    for code, names in code2names.items():
        for nm in names:
            for tg in targets:
                if nm == tg or nm.endswith('.' + tg):
                    code2tg[code] = tg
    time = 0
    out = []
    for ln in lines[i:]:
        s = ln.strip()
        if not s: continue
        if s[0] == '#':
            time = int(s[1:])
        elif s[0] in 'bB':
            p = s.split(); val, code = p[0][1:], p[1]
            if code in code2tg: out.append((time, code2tg[code], val))
        elif s[0] in '01xzXZ':
            val, code = s[0], s[1:]
            if code in code2tg: out.append((time, code2tg[code], val))
    return out

path = sys.argv[1]
targets = ['stall', 'flush_en', 'FA', 'FB']
for (t, name, val) in parse(path, targets):
    try: val = str(int(val, 2))
    except: pass
    print(f"t={t:>3} {name} = {val}")
