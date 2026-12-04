"""Checks that every AOB in deliveries/bindings.lua matches exactly once in the code of
Stronghold Crusader and Stronghold Crusader Extreme 1.41, and CHOOSE_GOODS exactly twice in .data.

    python tools/check_aobs.py ["<game folder>"]
"""
import os, re, sys
import pefile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = sys.argv[1] if len(sys.argv) > 1 else \
    r"C:\Program Files (x86)\Steam\steamapps\common\Stronghold Crusader Extreme"
EXES = ["Stronghold Crusader.exe", "Stronghold_Crusader_Extreme.exe"]

src = open(os.path.join(ROOT, "deliveries", "bindings.lua"), encoding="utf-8").read()
patterns = dict(re.findall(r'^\s+(\w+) = "([0-9A-F? ]+)",', src, re.M))
choose_goods = re.search(r'^local CHOOSE_GOODS = "([0-9A-F? ]+)"', src, re.M).group(1)


def sections(path, wanted):
    pe = pefile.PE(path, fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    data = open(path, "rb").read()
    for s in pe.sections:
        if wanted(s):
            yield base + s.VirtualAddress, data[s.PointerToRawData:s.PointerToRawData + s.SizeOfRawData]


def matches(found_in, pattern):
    rx = re.compile(b"".join(b"." if t == "?" else re.escape(bytes([int(t, 16)])) for t in pattern.split()), re.S)
    return [va + m.start() for va, data in found_in for m in rx.finditer(data)]


failed = False
for exe in EXES:
    path = os.path.join(GAME, exe)
    code = list(sections(path, lambda s: s.Characteristics & 0x20000000))
    data = list(sections(path, lambda s: s.Name.rstrip(b"\0") == b".data"))
    checks = [(n, code, p, 1) for n, p in sorted(patterns.items())] + [("chooseGoods", data, choose_goods, 2)]
    for name, found_in, pattern, count in checks:
        hits = matches(found_in, pattern)
        ok = len(hits) == count
        failed |= not ok
        print(f"{'ok  ' if ok else 'FAIL'} {exe:34} {name:14} {', '.join(hex(h) for h in hits) or 'not found'}")

print(f"{len(patterns) + 1} patterns", "FAILED" if failed else "all unique")
sys.exit(1 if failed else 0)
