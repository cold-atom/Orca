"""Executed inside the same offline WASI instance type as a reviewed job."""

import base64
import binascii
import csv
import hashlib
import io
import json
import math
import os
import re
import sqlite3
import struct
import sys
import wave
import zipfile
import zlib
from xml.etree import ElementTree

assert sys.platform == "wasi" and sys.flags.isolated
assert not os.environ and sys.argv == ["/fixture/program", "two words"]
with open("/inputs/0", "rb") as source:
    sample = source.read()
assert sample == b"ORCA"
assert base64.b64decode(b"T1JDQQ==") == sample
assert binascii.hexlify(sample) == b"4f524341"
assert zlib.decompress(zlib.compress(sample)) == sample
assert struct.unpack("<I", sample)[0] == int.from_bytes(sample, "little")
assert len(hashlib.sha256(sample).digest()) == 32
assert ElementTree.fromstring(b"<root>42</root>").text == "42"
connection = sqlite3.connect("file:/inputs/1?mode=ro&immutable=1", uri=True)
assert connection.execute("select count(*) from sqlite_master").fetchone() == (0,)
connection.close()
for path in ("/inputs/0", "/fixture/program", "/unauthorized"):
    try:
        open(path, "wb").close()
    except OSError:
        continue
    raise RuntimeError("Expected a read-only namespace")
with open("/work/summary.json", "w", encoding="utf-8") as dest:
    json.dump({"coverage": "complete", "data": ".".join(map(str, sys.version_info[:3]))}, dest)
