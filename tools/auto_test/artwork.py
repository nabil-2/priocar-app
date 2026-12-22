"""Reassemble screenshots without granting either app storage permissions."""
import base64
from pathlib import Path
import re
import sys

log = Path(sys.argv[1])
images = {}
for line in log.read_text(encoding="utf-8").splitlines():
    part = re.fullmatch(r"@PNG ([a-z-]+) (\d+) ([A-Za-z0-9+/=]+)", line)
    if not part:
        if line.strip():
            print(line)
        continue
    name, offset, data = part.groups()
    buf = images.setdefault(name, bytearray())
    if len(buf) != int(offset):
        sys.exit(f"Missing or reordered PNG chunk for {name}")
    buf.extend(base64.b64decode(data, validate=True))

for name, data in images.items():
    if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xaeB`\x82"):
        sys.exit(f"Incomplete PNG for {name}")
    (log.parent / f"{name}.png").write_bytes(data)

if "PRIOCAR_PANEL_PASSED" not in log.read_text(encoding="utf-8"):
    sys.exit("PrioCar media test failed")
for frame in ("red", "uncertain", "green", "long"):
    for kind in ("cover", "wide"):
        if f"{frame}-{kind}" not in images:
            sys.exit(f"Missing {frame} {kind}")
