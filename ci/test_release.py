"""Offline checks for the draft, retry and checksum gates. No network access."""
from contextlib import redirect_stdout
import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import release


class Preview(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.dist = root / "dist"
        self.dist.mkdir()
        (root / "desktop/src-tauri").mkdir(parents=True)
        (root / "desktop/src-tauri/tauri.conf.json").write_text('{"version": "2.0.0-preview.1"}')
        (root / "RELEASE.md").write_text("Preview")
        # The API and upload functions are replaced before entering the release path.
        self.releases = []
        ctx = patch.multiple(release, ROOT=root, DIST=self.dist, TAG="v2.0.0-preview.1",
                             api=self.api, upload=self.upload)
        env = patch.dict("os.environ", GITHUB_REPOSITORY=release.REPO, GITHUB_SHA="a" * 40)
        output = redirect_stdout(io.StringIO())
        for manager in (ctx, env, output):
            manager.__enter__()
            self.addCleanup(manager.__exit__, None, None, None)
        for name in release.FILES:
            (self.dist / name).write_text(name)

    def api(self, method, path, data=None):
        if method == "GET" and path.startswith("git/matching-refs"):
            return []
        if method == "GET" and path.startswith("releases?"):
            return self.releases
        if method == "POST" and path == "releases":
            self.assertTrue(data["draft"] and data["prerelease"])
            self.releases.append(dict(data, id=7, assets=[], html_url="offline"))
        elif method == "PATCH" and path == "releases/7":
            self.assertEqual(len(self.releases[0]["assets"]), 6)
            self.releases[0].update(data)
        else:
            self.assertEqual((method, path), ("GET", "releases/7"))
        return self.releases[0]

    def upload(self, release_id, name, size):
        self.assertTrue(self.releases[0]["draft"])
        self.assertEqual(release_id, 7)
        sha = hashlib.sha256((self.dist / name).read_bytes()).hexdigest()
        self.releases[0]["assets"].append(
            dict(name=name, size=size, state="uploaded", digest=f"sha256:{sha}"))

    def test_missing_or_changed_package_is_rejected(self):
        release.local_files(True)
        one = self.dist / release.FILES[0]
        one.write_text("changed")
        with self.assertRaises(RuntimeError):
            release.local_files(False)
        one.unlink()
        with self.assertRaises(RuntimeError):
            release.local_files(True)

    def test_failed_upload_leaves_draft_and_rerun_resumes(self):
        files = release.local_files(True)
        def interrupt_after_two(*args):
            if len(self.releases[0]["assets"]) == 2:
                raise TimeoutError
            self.upload(*args)
        with patch.object(release, "upload", interrupt_after_two):
            with self.assertRaises(TimeoutError):
                release.publish(files)
        self.assertTrue(self.releases[0]["draft"])
        release.publish(files)
        release.publish(files)
        self.assertEqual(len(self.releases), 1)
        self.assertFalse(self.releases[0]["draft"])
        self.assertTrue(self.releases[0]["prerelease"])
        self.assertTrue(release.check_assets(self.releases[0], files))

    def test_refuses_to_overwrite_other_build(self):
        files = release.local_files(True)
        release.publish(files)
        self.releases[0]["assets"][0]["digest"] = "sha256:bad"
        with self.assertRaises(RuntimeError):
            release.publish(files)
        self.releases[0].update(draft=True, body="Owner's own draft")
        with self.assertRaises(RuntimeError):
            release.publish(files)


if __name__ == "__main__":
    unittest.main()
