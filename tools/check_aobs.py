"""Checks that every AOB in deliveries/bindings.lua matches exactly once in the code of
Stronghold Crusader and Stronghold Crusader Extreme 1.41.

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


def code_sections(path):
    pe = pefile.PE(path, fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    data = open(path, "rb").read()
    for s in pe.sections:
        if s.Characteristics & 0x20000000:
            yield base + s.VirtualAddress, data[s.PointerToRawData:s.PointerToRawData + s.SizeOfRawData]


failed = False
for exe in EXES:
    sections = list(code_sections(os.path.join(GAME, exe)))
    for name, pattern in sorted(patterns.items()):
        rx = re.compile(b"".join(b"." if t == "?" else re.escape(bytes([int(t, 16)])) for t in pattern.split()), re.S)
        hits = [va + m.start() for va, data in sections for m in rx.finditer(data)]
        ok = len(hits) == 1
        failed |= not ok
        print(f"{'ok  ' if ok else 'FAIL'} {exe:34} {name:14} {', '.join(hex(h) for h in hits) or 'not found'}")

print(f"{len(patterns)} patterns", "FAILED" if failed else "all unique")
sys.exit(1 if failed else 0)
