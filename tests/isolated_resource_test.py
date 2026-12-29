"""Offline checks for the disposable runner's resource contracts."""

import io
from pathlib import Path
import stat
import unittest
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

from fixtures import isolated_resources as resources


class IsolatedResourcesTest(unittest.TestCase):
    def setUp(self):
        self.library = Path(__file__).with_name("fixtures").joinpath("isolated_recording_summary.awk").read_bytes()
        self.archive = resources.archive_for(self.library)
        self.versions = {"awk": "1.36.1"}

    def test_independent_archive_and_member_pins_and_exact_utility_version(self):
        self.assertEqual(resources.decode_archive(self.archive, resources.PINS, self.versions), ("prepared", self.library))
        self.assertEqual(resources.decode_archive(self.archive[:-1] + b"x", resources.PINS, self.versions), ("tampered", b""))
        wrong_member = {**resources.PINS, "sha256": "0" * 64}
        self.assertEqual(resources.decode_archive(self.archive, wrong_member, self.versions), ("tampered", b""))
        for versions in ({}, {"awk": "1.36.0"}, {"awk": "99.0.0"}):
            self.assertEqual(resources.decode_archive(self.archive, resources.PINS, versions), ("incompatible", b""))

    def test_unreviewed_members_and_archive_types_fail_even_with_matching_archive_hash(self):
        plain = stat.S_IFREG | 0o644
        with ZipFile(io.BytesIO(self.archive)) as zipped:
            manifest = zipped.read("manifest.json")
        clean = [("manifest.json", manifest, plain), (resources.MEMBER, self.library, plain)]
        variants = {
            "directory traversal": [clean[0], ("../" + resources.MEMBER, self.library, plain)],
            "absolute path": [clean[0], ("/" + resources.MEMBER, self.library, plain)],
            "duplicate name": [clean[0], ("./manifest.json", self.library, plain), clean[1]],
            "link": [clean[0], (resources.MEMBER, b"/inputs/0", stat.S_IFLNK | 0o777)],
            "special file": [clean[0], (resources.MEMBER, self.library, stat.S_IFIFO | 0o644)],
            "archive bomb entry": [clean[0], (resources.MEMBER, b"x" * (resources.MEMBER_LIMIT + 1), plain)],
            "incompatible manifest": [("manifest.json", manifest.replace(b"linux-x86_64", b"linux-arm64"), plain), clean[1]],
            "install hook or transitive dependency": [*clean, ("install.sh", b"exit 1\n", plain)],
        }
        for label, files in variants.items():
            with self.subTest(label=label):
                self.assert_invalid(self.archive_with(files))
        self.assert_invalid(self.archive_with(clean, compressed=True))
        self.assert_invalid(self.archive[:-22])

    def archive_with(self, files, compressed=False):
        output = io.BytesIO()
        with ZipFile(output, "w") as zipped:
            for name, content, mode in files:
                entry = ZipInfo(name)
                entry.create_system = 3
                entry.external_attr = mode << 16
                if compressed:
                    entry.compress_type = ZIP_DEFLATED
                zipped.writestr(entry, content)
        return output.getvalue()

    def assert_invalid(self, archive):
        pins = {**resources.PINS, "archive_bytes": len(archive), "archive_sha256": resources.sha256(archive)}
        self.assertEqual(resources.decode_archive(archive, pins, self.versions), ("invalid_archive", b""))

    def test_separate_fixed_routes_and_query(self):
        catalog = resources.catalog({"dependency": 1234, "documentation": 1235})
        self.assertEqual(catalog["prepare_isolated_dependency"]["url"], "http://127.0.0.1:1234/fixtures/recording-summary-1.0.0.zip")
        self.assertEqual(catalog["lookup_isolated_documentation"]["url"], "http://192.0.2.1:1235/reference")
        self.assertEqual(resources.ROUTES["documentation"].url(1235), "http://192.0.2.1:1235/reference?topic=recording-summary")
        with self.assertRaises(ValueError):
            resources.ROUTES["documentation"].url(80)


if __name__ == "__main__":
    unittest.main()
