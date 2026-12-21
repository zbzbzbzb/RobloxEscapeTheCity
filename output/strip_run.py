# Runs the pure Luau specs under plain Lua 5.4 by stripping Luau-only syntax from COPIES. Not real Luau.
import re, sys, os, shutil, subprocess, tempfile
repo, lua = sys.argv[1], sys.argv[2]
specs = sys.argv[3:]

def strip_types_in_sig(line):
    # remove ": type" in parameter lists and return types of function headers
    m = re.search(r'function\s*[\w.:]*\s*\(', line)
    if not m: return line
    i = m.end(); depth = 1; j = i
    while j < len(line) and depth:
        if line[j] == '(': depth += 1
        elif line[j] == ')': depth -= 1
        j += 1
    params = line[i:j-1]; rest = line[j:]
    # split params on top-level commas
    out = []; d = 0; cur = ''
    for ch in params:
        if ch in '({<': d += 1
        if ch in ')}>': d -= 1
        if ch == ',' and d == 0: out.append(cur); cur = ''
        else: cur += ch
    out.append(cur)
    out = [re.sub(r':.*$', '', p.strip()) for p in out if p.strip()]
    rest = '' if rest.lstrip().startswith(':') else rest
    return line[:i] + ', '.join(out) + ')' + rest

def strip(src, rel=None):
    # multi-line / single-line export type
    lines = src.split('\n'); res = []; i = 0
    while i < len(lines):
        l = lines[i]
        if re.match(r'\s*(export\s+)?type\s+\w+\s*=', l):
            d = l.count('{') - l.count('}')
            while d > 0:
                i += 1; d += lines[i].count('{') - lines[i].count('}')
            i += 1; continue
        res.append(l); i += 1
    out = []
    for l in res:
        if l.strip().startswith('--'): out.append(l); continue
        l = strip_types_in_sig(l)
        l = re.sub(r'\s*::\s*(\{(?:[^{}]|\{[^{}]*\})*\}|[\w.]+)', '', l)
        l = re.sub(r'^(\s*local\s+\w+)\s*:\s*[^=]+?=', r'\1 =', l)
        l = re.sub(r'^(\s*local\s+\w+)\s*:\s*[^=]+$', r'\1', l)
        m = re.match(r'^(\s*)([\w.\[\]]+)\s*([+\-])=\s*(.*)$', l)
        if m: l = f'{m[1]}{m[2]} = {m[2]} {m[3]} {m[4]}'
        m = re.match(r'^(\s*)([\w.\[\]]+)\s*,\s*([\w.\[\]]+)\s*=\s*(.*)$', l)
        l = re.sub(r'(?<![\w])if\s+(.+?)\s+then\s+(.+?)\s+else\s+(.+?)(?=[,)]\s*$|\s*$)',
                   lambda mm: f'(function() if {mm[1]} then return {mm[2]} else return {mm[3]} end end)()', l) if re.search(r'(=|return|\()\s*if\s', l) else l
        l = re.sub(r'require\("\.\./src/([\w/]+)"\)', lambda mm: 'require("src.' + mm[1].replace('/', '.') + '")', l)
        if rel:
            def fix(mm):
                parts = rel.split('/')[:-1]
                n = mm[1].count('.Parent')
                parts = parts[:len(parts) - (n - 1)] if n > 1 else parts
                return 'require("' + '.'.join(parts + mm[2].split('.')) + '")'
            l = re.sub(r'require\(script((?:\.Parent)+)\.([\w.]+)\)', fix, l)
        out.append(l)
    return '\n'.join(out)

tmp = tempfile.mkdtemp(prefix='luau-strip-')
for root, _, files in os.walk(os.path.join(repo, 'src')):
    for f in files:
        if f.endswith('.luau'):
            rel = os.path.relpath(os.path.join(root, f), repo)
            dst = os.path.join(tmp, rel[:-5] + '.lua'); os.makedirs(os.path.dirname(dst), exist_ok=True)
            open(dst, 'w').write(strip(open(os.path.join(root, f)).read(), rel))
prelude = '''
table.find = table.find or function(t, v) for i, x in ipairs(t) do if x == v then return i end end return nil end
math.clamp = math.clamp or function(x, a, b) return math.max(a, math.min(b, x)) end
'''
rc = 0
for spec in specs:
    code = open(os.path.join(repo, 'tests', spec + '.spec.luau')).read()
    code = strip(code)
    # dynamic require in the roster test
    code = code.replace('require("../src/ReplicatedStorage/Configs/Weapons/" .. n .. "Config")', 'require("src.ReplicatedStorage.Configs.Weapons." .. n .. "Config")')
    p = os.path.join(tmp, spec + '.lua'); open(p, 'w').write(prelude + code)
    print('=== ' + spec + ' ===', flush=True)
    r = subprocess.run([lua, '-e', 'package.path="./?.lua;"..package.path', spec + '.lua'], cwd=tmp, env=dict(os.environ, LD_LIBRARY_PATH=sys.argv[0] and os.environ.get('LD_LIBRARY_PATH', '')))
    rc |= r.returncode
print('stripped copies in', tmp)
sys.exit(rc)
