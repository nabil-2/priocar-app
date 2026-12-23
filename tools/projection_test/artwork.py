"""Reassemble ImageReader captures from chunked instrumentation reports."""
import base64
from pathlib import Path
import re
import struct
import sys

log = Path(sys.argv[1])
frames = {}
passed = False
for line in log.read_text(encoding="utf-8").splitlines():
    part = re.fullmatch(r"@FRAME ((?:800x480|1280x720)(?:-(?:focus|full|remaining|rotated|harbour))?) (\d+) ([A-Za-z0-9+/=]+)", line)
    if not part:
        if line.strip():
            print(line)
        if "PRIOCAR_PROJECTION_PASSED" in line:
            passed = True
        continue
    name, offset, data = part.groups()
    buf = frames.setdefault(name, bytearray())
    if len(buf) != int(offset):
        sys.exit(f"Missing or reordered capture chunk for {name}")
    buf.extend(base64.b64decode(data, validate=True))

for name, data in frames.items():
    if (not data.startswith(b"\x89PNG\r\n\x1a\n")
            or not data.endswith(b"IEND\xaeB`\x82")
            or struct.unpack_from(">II", data, 16) != tuple(map(int, name.partition("-")[0].split("x")))):
        sys.exit(f"Invalid PNG for {name}")
    output = log.parent / f"projection-{name}.png"
    output.write_bytes(data)
    print(output)

expected = {"800x480", "1280x720"}
if any(name.endswith("-focus") for name in frames):
    expected |= {name + suffix for name in expected for suffix in ("-focus", "-full", "-remaining")}
    expected.add("1280x720-rotated")
if any(name.endswith("-harbour") for name in frames):
    expected.update({"800x480-harbour", "1280x720-harbour"})
if not passed or set(frames) != expected:
    sys.exit("PrioCar projection check failed")
