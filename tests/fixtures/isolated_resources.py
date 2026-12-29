"""Synthetic acquisition and documentation policies. Never installed with the addon."""

from dataclasses import dataclass
import hashlib
from http.client import HTTPConnection, HTTPException
import io
import json
import socket
import stat
import sys
from zipfile import BadZipFile, ZipFile, ZipInfo, ZIP_STORED


DEPENDENCY = "recording-summary"
VERSION = "1.0.0"
MEMBER = "recording-summary.awk"
MOUNT = "/fixture/" + MEMBER
MANIFEST = {
    "id": DEPENDENCY, "version": VERSION, "platform": "linux-x86_64",
    "license": "MIT", "requires": {"awk": "1.36.1"},
}
PINS = {
    "bytes": 726, "sha256": "a9294d9246d3857f12eba0d2611732292a643a7b2c825c27c74fe35c21d6c193",
    "archive_bytes": 1082, "archive_sha256": "d89eef7e5513cda7e3f9b70a2235cd2756b3afdd5832036821d745f2ea74ad04",
}
ARCHIVE_LIMIT = 4096
MEMBER_LIMIT = 2048
DOCUMENT_LIMIT = 1024
FETCH_SECONDS = 1.5
FETCH_ERRORS = {10: "offline", 11: "timeout", 12: "blocked", 13: "invalid_response"}


@dataclass(frozen=True)
class Route:
    host: str
    target: str
    content_type: str
    limit: int

    def url(self, port):
        if type(port) is not int or not 1024 <= port <= 65535:
            raise ValueError("Expected a provisioned fixture port")
        return f"http://{self.host}:{port}{self.target}"


ROUTES = {
    "dependency": Route("127.0.0.1", f"/fixtures/{DEPENDENCY}-{VERSION}.zip", "application/zip", ARCHIVE_LIMIT),
    # TEST-NET-1 exists only on the private fixture interface. In particular
    # this policy cannot use the artifact or model's loopback destinations.
    "documentation": Route("192.0.2.1", f"/reference?topic={DEPENDENCY}", "text/plain; charset=utf-8", DOCUMENT_LIMIT),
}


def approved_url(kind, port):
    return ROUTES[kind].url(port).partition("?")[0]


def catalog(ports):
    return {
        "prepare_isolated_dependency": {
            **PINS, "id": DEPENDENCY, "version": VERSION, "mount": MOUNT,
            "license": MANIFEST["license"], "requires": "awk", "requires_version": MANIFEST["requires"]["awk"],
            "url": approved_url("dependency", ports["dependency"]),
        },
        "lookup_isolated_documentation": {
            "topic": DEPENDENCY, "url": approved_url("documentation", ports["documentation"]),
            "max_bytes": DOCUMENT_LIMIT,
        },
    }


def archive_for(library):
    """Build the deterministic synthetic package; this is test setup only."""
    output = io.BytesIO()
    with ZipFile(output, "w", compression=ZIP_STORED) as zipped:
        manifest = json.dumps(MANIFEST, sort_keys=True, separators=(",", ":")).encode("ascii")
        for name, data in (("manifest.json", manifest), (MEMBER, library)):
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = (stat.S_IFREG | 0o644) << 16
            zipped.writestr(entry, data)
    return output.getvalue()


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def library_matches(library, record):
    return (0 < len(library) <= MEMBER_LIMIT and len(library) == record["bytes"]
            and sha256(library) == record["sha256"])


def decode_archive(data, record, versions):
    if not (0 < len(data) == record["archive_bytes"] <= ARCHIVE_LIMIT
            and sha256(data) == record["archive_sha256"]):
        return "tampered", b""
    if any(versions.get(tool) != version for tool, version in MANIFEST["requires"].items()):
        return "incompatible", b""
    try:
        with ZipFile(io.BytesIO(data), "r") as zipped:
            entries = zipped.infolist()
            if len(entries) != 2 or {entry.orig_filename for entry in entries} != {"manifest.json", MEMBER}:
                return "invalid_archive", b""
            for entry in entries:
                if (entry.file_size <= 0 or entry.file_size > MEMBER_LIMIT
                        or entry.compress_type != ZIP_STORED or entry.compress_size != entry.file_size
                        or entry.flag_bits or entry.extra or entry.comment or entry.create_system != 3
                        or entry.external_attr >> 16 != (stat.S_IFREG | 0o644)):
                    return "invalid_archive", b""
            expected = json.dumps(MANIFEST, sort_keys=True, separators=(",", ":")).encode("ascii")
            if zipped.comment or zipped.read("manifest.json") != expected:
                return "invalid_archive", b""
            library = zipped.read(MEMBER)
            if not library_matches(library, record):
                return "tampered", b""
    except (BadZipFile, EOFError, NotImplementedError, OSError, RuntimeError, ValueError):
        return "invalid_archive", b""
    return "prepared", library


def fetch(kind, port):
    """A worker takes only a trusted kind and port: no proxy, redirects, or user data."""
    route = ROUTES[kind]
    route.url(port)  # Refuse invalid ports before any network activity.
    endpoint = HTTPConnection(route.host, port, timeout=FETCH_SECONDS)
    try:
        endpoint.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        endpoint.sock.settimeout(FETCH_SECONDS)
        endpoint.sock.connect((route.host, port))
        endpoint.request("GET", route.target, headers={"Accept": route.content_type, "Connection": "close"})
        with endpoint.getresponse() as response:
            if 300 <= response.status < 400:
                return 12, b""
            if response.status != 200:
                return 13, b""
            lengths = response.headers.get_all("Content-Length", [])
            if (len(lengths) != 1 or not lengths[0].isascii() or not lengths[0].isdecimal()
                    or len(lengths[0]) > 5 or not 0 < int(lengths[0]) <= route.limit
                    or response.headers.get_all("Content-Type", []) != [route.content_type]
                    or response.headers.get_all("Content-Encoding") is not None
                    or response.headers.get_all("Transfer-Encoding") is not None):
                return 13, b""
            received = response.read(route.limit + 1)
            if len(received) != int(lengths[0]):
                return 13, b""
            return 0, received
    except TimeoutError:
        return 11, b""
    except OSError:
        return 10, b""
    except HTTPException:
        return 13, b""
    finally:
        endpoint.close()


if __name__ == "__main__":
    try:
        code, body = fetch(sys.argv[1], int(sys.argv[2]))
    except (IndexError, KeyError, ValueError):
        code, body = 12, b""
    sys.stdout.buffer.write(body)
    sys.exit(code)
