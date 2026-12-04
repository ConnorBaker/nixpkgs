from pathlib import Path
import struct
import subprocess


def with_header(image, version, *, kind=2, machine=190, osabi=0x33, abi=7):
    data = bytearray(image)
    data[7:9] = bytes([osabi, abi])
    struct.pack_into("<HHI", data, 16, kind, machine, version)
    return data


source = Path("note.o").read_bytes()
expected = Path("scrubbed.o").read_bytes()
output = Path("legacy-output")


def check(version, accepted, **fields):
    Path("legacy-input").write_bytes(with_header(source, version, **fields))
    output.unlink(missing_ok=True)
    result = subprocess.run(["./nvlink", "-o", output], capture_output=True)
    assert result.returncode == (0 if accepted else 1), (version, fields, result.stderr)
    if accepted:
        assert output.read_bytes() == with_header(expected, version, **fields), (version, fields)


for version in (110, 115, 118, 120, 128, 129):
    check(version, True)
for version in (0, 109, 119, 130):
    check(version, False)
for fields in (dict(kind=1), dict(machine=62), dict(osabi=0x41), dict(abi=8)):
    check(115, False, **fields)
check(1, True, osabi=0x41, abi=8)
