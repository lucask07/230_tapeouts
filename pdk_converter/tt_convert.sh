#!/usr/bin/env bash
# Convert a standard Tiny Tapeout Verilog project between foundry templates.
set -euo pipefail
if [[ $# != 2 ]]; then echo 'Usage: bash tt_convert.sh <ihp|gf|sky> <ihp|gf|sky>' >&2; exit 2; fi
normalize() { case "$1" in ihp|ihp-sg13g2|ihp-sg13cmos5l) echo ihp;; gf|gf180|gf180mcuD) echo gf;; sky|sky130|sky130A) echo sky;; *) echo "Unknown PDK: $1" >&2; return 2;; esac; }
from=$(normalize "$1"); to=$(normalize "$2")
[[ "$from" != "$to" ]] || { echo 'Source and target are identical'; exit 2; }
cd "$(git rev-parse --show-toplevel)"
[[ -z $(git status --porcelain --untracked-files=no) ]] || { echo 'Commit or stash tracked changes first.' >&2; exit 1; }
for f in info.yaml test/Makefile test/tb.v src/config.json .devcontainer/Dockerfile; do [[ -f "$f" ]] || { echo "Missing $f" >&2; exit 1; }; done
case "$from" in ihp) pattern='ihp-sg13';; gf) pattern='gf180mcu';; sky) pattern='sky130';; esac
grep -Eq "ENV PDK=${pattern}" .devcontainer/Dockerfile || { echo 'Source PDK does not match Dockerfile.' >&2; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for p in "$from" "$to"; do
  git clone --quiet --depth 1 --branch main "https://github.com/TinyTapeout/tt${p}-verilog-template.git" "$tmp/$p"
  echo "Template $p: $(git -C "$tmp/$p" rev-parse HEAD)"
done
python3 - "$tmp/$from" "$tmp/$to" "$tmp/stage" <<'PY'
import sys, re, json, pathlib, shutil
old,new,stage=map(pathlib.Path,sys.argv[1:]); root=pathlib.Path.cwd()
def read(p): return p.read_text()
def fail(msg): raise SystemExit(msg)
def put(p,s):
    q=stage/p; q.parent.mkdir(parents=True,exist_ok=True); q.write_text(s)
# Copy target infrastructure, leaving unrelated custom files untouched.
for folder in ('.devcontainer','.github/workflows','.vscode'):
    for f in (new/folder).rglob('*'):
        if f.is_file():
            p=f.relative_to(new)
            q=stage/p; q.parent.mkdir(parents=True,exist_ok=True); shutil.copy2(f,q)
for p in ('test/requirements.txt',):
    if (new/p).exists(): put(p,read(new/p))
# Preserve the project Makefile, swapping only its gate-level block.
def gate(s):
    m=re.search(r'(?ms)^else[^\n]*\n.*?^endif\b[^\n]*',s)
    if not m: fail('Cannot locate standard gate-level Makefile block')
    return m
m=read(root/'test/Makefile'); g=gate(m); target=gate(read(new/'test/Makefile'))
put('test/Makefile',m[:g.start()]+target.group()+m[g.end():])
# Transfer only GL_TEST conditional blocks in the standard testbench.
def blocks(s): return list(re.finditer(r'(?m)^[ \t]*`ifdef GL_TEST\s*\n[\s\S]*?^[ \t]*`endif[^\n]*\n',s))
def split(s):
    inst=re.search(r'(?m)^\s*\w+\s+user_project\s*\(',s)
    if not inst: fail('Nonstandard testbench instance: review test/tb.v manually')
    bs=blocks(s); return ([b.group() for b in bs if b.start()<inst.start()], [b.group() for b in bs if b.start()>=inst.start()])
b=read(root/'test/tb.v'); a,c=split(b); oa,oc=split(read(old/'test/tb.v')); na,nc=split(read(new/'test/tb.v'))
if (a,c)!=(oa,oc) and (a or c): fail('Custom GL_TEST blocks detected; review test/tb.v manually')
for x in reversed(blocks(b)): b=b[:x.start()]+b[x.end():]
inst=re.search(r'(?m)^[ \t]*\w+\s+user_project\s*\([^\n]*\n',b)
if not inst: fail('Cannot locate testbench instance line')
b=b[:inst.end()]+''.join(nc)+b[inst.end():]; b=b[:inst.start()]+''.join(na)+b[inst.start():]
put('test/tb.v',b)
# Use target physical defaults, carrying only intentional portable overrides.
config='src/config.json'; existing=json.loads(read(root/config)); source=json.loads(read(old/config)); target_text=read(new/config)
portable={'CLOCK_PERIOD','CLOCK_PORT','PL_TARGET_DENSITY_PCT','PL_RESIZER_HOLD_SLACK_MARGIN','GRT_RESIZER_HOLD_SLACK_MARGIN'}
for k,v in existing.items():
    if k=='//' or source.get(k)==v: continue
    if k in portable:
        pat=r'(?m)(^\s*"'+re.escape(k)+r'"\s*:\s*)([^\n]+?)(,?\s*$)'
        target_text,n=re.subn(pat,lambda m:m[1]+json.dumps(v)+m[3],target_text)
        if not n: fail('Target missing portable setting '+k)
    else: print('Review old configuration override (not carried):',k,repr(v))
json.loads(target_text); put(config,target_text)
# Preserve project metadata; update only template-specific tile comments.
info=read(root/'info.yaml'); ti=read(new/'info.yaml')
version=lambda s: re.search(r'(?m)^yaml_version:\s*(\d+)',s).group(1)
if version(info)!=version(ti): fail('YAML schema differs; migrate info.yaml manually first')
valid=re.search(r'Valid values:\s*([^\n]+)',ti); tile=re.search(r'(?m)^\s*tiles:\s*[\"\']?(\d+x\d+)',info)
if valid and tile and tile[1] not in re.findall(r'\d+x\d+',valid[1]): fail('Tile size unsupported in target: '+tile[1])
for prefix in ('# How many tiles your design occupies?',):
    line=next((l for l in ti.splitlines() if prefix in l),None)
    if line: info=re.sub(r'(?m)^.*'+re.escape(prefix)+r'.*$',lambda m:line,info)
if valid: info=re.sub(r'Valid values:[^\n]+',lambda m:valid.group(),info)
put('info.yaml',info)
# All checks above happen before touching the repository.
for f in sorted(stage.rglob('*')):
    if f.is_file():
        p=f.relative_to(stage); dest=root/p; dest.parent.mkdir(parents=True,exist_ok=True); shutil.copy2(f,dest); print('Updated',p)
# Report obsolete files rather than silently removing custom infrastructure.
for folder in ('.devcontainer','.github/workflows','.vscode'):
    for f in (old/folder).rglob('*'):
        if f.is_file() and not (new/f.relative_to(old)).exists() and (root/f.relative_to(old)).exists(): print('Review obsolete template file:',f.relative_to(old))
PY
git diff --stat
echo 'Review git diff, rebuild the dev container, run RTL tests, then commit/push and check GDS and gate-level tests.'
