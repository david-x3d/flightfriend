"""Stops the build when the program is not marked with the SDK it was built with. Usage: check_sdk.py <program> <version>"""
import struct
import sys

data = open(sys.argv[1], "rb").read()
count, at = struct.unpack_from("<I", data, 16)[0], 32
found = None
for _ in range(count):
    command, size = struct.unpack_from("<II", data, at)
    if command == 0x32:  # LC_BUILD_VERSION
        sdk = struct.unpack_from("<I", data, at + 16)[0]
        found = f"{sdk >> 16}.{sdk >> 8 & 255}"
    at += size
print("SDK in the program:", found)
if found != ".".join(sys.argv[2].split(".")[:2]):
    sys.exit(f"error: expected SDK {sys.argv[2]}")
