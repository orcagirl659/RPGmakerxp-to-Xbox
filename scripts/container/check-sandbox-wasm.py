#!/usr/bin/env python3
# Fails unless the sandbox WASM exports the asyncify functions that stage 2's indexer needs. Ruby's build
# ignores a failed `wasm-opt --asyncify` step, so without this check a broken sandbox.wasm surfaces only in stage 2.
import sys

NEEDED = {"asyncify_start_unwind", "asyncify_stop_unwind", "asyncify_start_rewind", "asyncify_stop_rewind"}

def leb(data, i):
    result = shift = 0
    while True:
        b = data[i]
        i += 1
        result |= (b & 0x7F) << shift
        shift += 7
        if b < 0x80:
            return result, i

path = sys.argv[1]
data = open(path, "rb").read()
if data[:4] != b"\0asm":
    sys.exit(f"!! {path} is not a WASM module")
exports, i = set(), 8
while i < len(data):
    section_id = data[i]
    size, i = leb(data, i + 1)
    if section_id == 7:
        count, j = leb(data, i)
        for _ in range(count):
            length, j = leb(data, j)
            name = data[j:j + length].decode()
            kind = data[j + length]
            _, j = leb(data, j + length + 1)
            if kind == 0:
                exports.add(name)
    i += size
missing = NEEDED - exports
if missing:
    sys.exit(f"!! {path} lacks asyncify exports {sorted(missing)}: did wasm-opt --asyncify fail? (see the build log)")
print(f"OK: {path} is asyncified.")
