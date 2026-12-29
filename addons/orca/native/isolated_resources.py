"""One launch, one fixed public resource request. No project or model context.

Optional Kaitai Struct runtime v0.11 notice (the fetched .py is unchanged):
https://raw.githubusercontent.com/kaitai-io/kaitai_struct_python_runtime/ae1225d184ad9f888449509f6d32d0b9c8955ba9/LICENSE

MIT License

Copyright (c) 2015-2025 Kaitai Project

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""

import base64
import hashlib
from http.client import HTTPSConnection
from ipaddress import IPv4Address, IPv4Network
import json
import re
import signal
import socket
import ssl
import sys


# Keep the fixed public routes and pins in sync with isolated_resource_catalog.gd.
DEPENDENCY_ID = "kaitaistruct"
DEPENDENCY_HOST = "raw.githubusercontent.com"
DEPENDENCY_PATH = "/kaitai-io/kaitai_struct_python_runtime/ae1225d184ad9f888449509f6d32d0b9c8955ba9/kaitaistruct.py"
DEPENDENCY_BYTES = 34260
DEPENDENCY_SHA256 = "27715071dc49dc915efeed1f61fd61233bec5a6ad2afc6a067aa607b0c691a30"

DOCUMENTATION_HOST = "docs.python.org"
DOCUMENTATION_PATH = "/3.12/_sources/library/"
DOCUMENTATION = {
    "struct": "Alternatively, the first character of the format string",
    "csv": ".. function:: reader(",
    "json": ".. function:: load(",
    "wave": ".. function:: open(",
    "zipfile": ".. method:: ZipFile.infolist(",
    "zlib": ".. method:: Decompress.decompress(",
}
DISALLOWED_TEXT = re.compile(
    r"[\x00-\x08\x0b-\x1f\x7f-\x9f\u061c\u200e\u200f"
    r"\u202a-\u202e\u2066-\u2069\ufeff\ufffd]"
)

MAX_REQUEST_BYTES = 256
MAX_SOURCE_BYTES = 64 * 1024
MAX_EXCERPT_BYTES = 1024
SOCKET_SECONDS = 3.0
REQUEST_SECONDS = 6.0
# Exclude protocol assignments and deprecated 6to4 relays even on Python
# versions whose ipaddress classifications treat some of them as global.
SPECIAL_NETWORKS = (IPv4Network("192.0.0.0/24"), IPv4Network("192.88.99.0/24"))


class ResourceFailure(Exception):
    pass


class PublicConnection(HTTPSConnection):
    def __init__(self, host):
        self.tls = ssl.create_default_context()
        super().__init__(host, port=443, timeout=SOCKET_SECONDS, context=self.tls)

    def connect(self):
        answers = socket.getaddrinfo(self.host + ".", self.port, socket.AF_INET,
                                     socket.SOCK_STREAM, socket.IPPROTO_TCP)
        if not answers:
            raise ResourceFailure("offline")
        address = IPv4Address(answers[0][4][0])
        if (not address.is_global or address.is_multicast
                or any(address in network for network in SPECIAL_NETWORKS)):
            raise ResourceFailure("blocked")

        # Dial the checked numeric address directly. TLS still verifies the
        # fixed public hostname; there is no proxy or second DNS resolution.
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as raw:
            raw.settimeout(self.timeout)
            raw.connect((str(address), self.port))
            self.sock = self.tls.wrap_socket(raw, server_hostname=self.host)


def fetch(host, path):
    endpoint = PublicConnection(host)
    try:
        endpoint.request("GET", path, headers={
            "Accept": "text/plain",
            "Accept-Encoding": "identity",
            "Connection": "close",
        })
        with endpoint.getresponse() as response:
            if 300 <= response.status < 400:
                raise ResourceFailure("blocked")
            if response.status != 200 or response.headers.defects:
                raise ResourceFailure("invalid_response")
            headers = response.headers
            if any(name in headers for name in ("Content-Encoding", "Transfer-Encoding", "Content-Range")):
                raise ResourceFailure("invalid_response")
            types = headers.get_all("Content-Type", [])
            if len(types) != 1 or types[0].lower() not in ("text/plain", "text/plain; charset=utf-8"):
                raise ResourceFailure("invalid_response")
            lengths = headers.get_all("Content-Length", [])
            if len(lengths) != 1 or not lengths[0].isascii() or not lengths[0].isdecimal() or len(lengths[0]) > 5:
                raise ResourceFailure("invalid_response")
            size = int(lengths[0])
            if not 0 < size <= MAX_SOURCE_BYTES:
                raise ResourceFailure("invalid_response")
            data = response.read(size)
            if len(data) != size:
                raise ResourceFailure("invalid_response")
            return data
    finally:
        endpoint.close()


def excerpt(data, marker):
    text = data.decode("utf-8").replace("\r\n", "\n")
    if DISALLOWED_TEXT.search(text):
        raise ResourceFailure("invalid_response")
    match = re.search("^" + re.escape(marker), text, re.MULTILINE)
    if not match:
        raise ResourceFailure("invalid_response")
    section = text[match.start():].encode("utf-8")[:MAX_EXCERPT_BYTES + 1]
    if len(section) > MAX_EXCERPT_BYTES:
        section, newline, _ = section.rpartition(b"\n")
        if not newline:
            raise ResourceFailure("invalid_response")
    return section.decode("utf-8").rstrip()


def unique_object(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError("Duplicate request field")
    return fields


def handle(request_bytes):
    if len(request_bytes) > MAX_REQUEST_BYTES:
        raise ResourceFailure("invalid")
    try:
        request = json.loads(request_bytes.decode("utf-8"), object_pairs_hook=unique_object)
    except ValueError as error:
        raise ResourceFailure("invalid") from error
    if not isinstance(request, dict) or request.keys() != {"kind", "key"}:
        raise ResourceFailure("invalid")
    kind, key = request["kind"], request["key"]
    if not isinstance(kind, str) or not isinstance(key, str):
        raise ResourceFailure("invalid")

    if kind == "dependency" and key == DEPENDENCY_ID:
        library = fetch(DEPENDENCY_HOST, DEPENDENCY_PATH)
        if len(library) != DEPENDENCY_BYTES or hashlib.sha256(library).hexdigest() != DEPENDENCY_SHA256:
            raise ResourceFailure("tampered")
        return {"status": "prepared", "library": base64.b64encode(library).decode("ascii")}
    if kind == "documentation" and key in DOCUMENTATION:
        data = fetch(DOCUMENTATION_HOST, DOCUMENTATION_PATH + key + ".rst.txt")
        return {"status": "retrieved", "excerpt": excerpt(data, DOCUMENTATION[key])}
    raise ResourceFailure("invalid")


def deadline_expired(_signum, _frame):
    raise TimeoutError


def main():
    signal.signal(signal.SIGALRM, deadline_expired)
    try:
        # The owner additionally needs a process wall deadline, including any
        # resolver wait that delays delivery of a Python signal handler.
        signal.setitimer(signal.ITIMER_REAL, REQUEST_SECONDS)
        report = handle(sys.stdin.buffer.read(MAX_REQUEST_BYTES + 1))
    except ResourceFailure as error:
        report = {"status": error.args[0]}
    except TimeoutError:
        report = {"status": "timeout"}
    except ssl.SSLError:
        report = {"status": "blocked"}
    except OSError:
        report = {"status": "offline"}
    except Exception:
        report = {"status": "invalid_response"}
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
    reply = json.dumps(report, ensure_ascii=False, separators=(",", ":"))
    sys.stdout.buffer.write((reply + "\n").encode("utf-8"))


if __name__ == "__main__":
    main()
