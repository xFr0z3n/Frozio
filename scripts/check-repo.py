#!/usr/bin/env python3
"""Repository rules, run on every pull request (.github/workflows/checks.yml) and before a build by hand.

After Retrine's scripts/check-repo-rules.py (github.com/oneulddu/Retrine, GPL-3.0): fast checks that need no Mac.
  1. Every source file that says it was adapted from another project is listed in docs/LICENSES.md.
  2. No settings key (NSString *const … = @"fz.…") is defined twice under different names.
  3. No NSLog in Source/ (FZLog / FZLogError, which the release build compiles out).
  4. Every hook label (the last string given to FZHook…) is unique, so the log says which hook it was.
Exits 1 with one line per problem.
"""
import pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "Source"
problems = []

licenses = (ROOT / "docs/LICENSES.md").read_text(encoding="utf-8")
ADAPTED = re.compile(r"adapted from|ported from|from taurus|taurus/tweak|VolumeBoostYT|Retrine|SGR[A-Z]\w+\.(?:m|x)", re.I)
for f in sorted(SRC.rglob("*.[mh]")):
    head = "\n".join(f.read_text(encoding="utf-8", errors="replace").splitlines()[:6])
    if not ADAPTED.search(head):
        continue
    rel = f.relative_to(ROOT).as_posix()
    stem = rel.rsplit(".", 1)[0]
    if rel not in licenses and stem + ".h/.m" not in licenses and stem + ".m" not in licenses and stem + ".h" not in licenses \
            and f.parent.relative_to(ROOT).as_posix() + "/" not in licenses:
        problems.append(f"{rel}: says it is adapted from another project but isn't in docs/LICENSES.md")

keys = {}
KEY = re.compile(r'NSString\s*\*\s*const\s+(\w+)\s*=\s*@"(fz\.[^"]+)"')
for f in sorted(SRC.rglob("*.m")):
    for name, key in KEY.findall(f.read_text(encoding="utf-8", errors="replace")):
        keys.setdefault(key, set()).add(name)
for key, names in sorted(keys.items()):
    if len(names) > 1:
        problems.append(f'settings key "{key}" is defined by {", ".join(sorted(names))}')

for f in sorted(SRC.rglob("*.m")):
    for n, line in enumerate(f.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        if re.search(r"(?<![\w.])NSLog\s*\(", line) and not line.lstrip().startswith("//"):
            problems.append(f"{f.relative_to(ROOT)}:{n}: NSLog (use FZLog)")

labels = {}
HOOK = re.compile(r'FZHook\w*\([^;]*?,\s*"([^"]+)"\s*\)\s*;', re.S)
for f in sorted(SRC.rglob("*.m")):
    for label in HOOK.findall(f.read_text(encoding="utf-8", errors="replace")):
        labels.setdefault(label, []).append(f.relative_to(ROOT).as_posix())
for label, files in sorted(labels.items()):
    if len(files) > 1:
        problems.append(f'hook label "{label}" is used {len(files)} times ({", ".join(sorted(set(files)))})')

for p in problems:
    print(p)
print(f"check-repo: {len(problems)} problem(s)", file=sys.stderr)
sys.exit(1 if problems else 0)
