"""Exercise bash reading a pipe while the login prompt reads a terminal."""
import os
import pathlib
import re
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


class Wrappers(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.bin = pathlib.Path(tmp.name)
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                        LOG=str(self.bin / "log"), SOURCE=str(ROOT / "rex-steamos.sh"))
        self.mock("curl", """
case "$*" in
  *Steam-Deck.Rex/*/rex-steamos.sh*) ;;
  *) exit 2 ;;
esac
echo "$PWD" > "$LOG.dir"
case "${FAIL:-}" in
  curl) exit 22 ;;
  digest) echo bad > rex-steamos.sh ;;
  *) cp "$SOURCE" rex-steamos.sh ;;
esac""")
        self.mock("sudo", 'echo "$*" > "$LOG"; exit "${RC:-0}"')
        self.mock("tailscale", """echo '{"Self":{"UserID":2},"User":{"1":{"LoginName":"other@example.org"},"2":{"LoginName":"owner@example.org"}}}'""")

    def mock(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\nset -eu\n" + body + "\n")
        path.chmod(0o755)

    def invoke(self, action, *args, code=0, **env):
        script = (ROOT / f"curl_{action}.sh").read_bytes()
        run = subprocess.run(["bash", "-s", "--", *args], input=script,
                             env={**self.env, **env}, capture_output=True, timeout=10)
        self.assertEqual(run.returncode, code, run.stderr)
        self.check_cleanup()

    def check_cleanup(self):
        path = self.bin / "log.dir"
        if path.exists():
            self.assertFalse(pathlib.Path(path.read_text().strip()).exists())

    def test_pinned_installer(self):
        for action in ("install", "uninstall"):
            script = (ROOT / f"curl_{action}.sh").read_text()
            pin = re.search(r"Steam-Deck[.]Rex/([a-f0-9]{40})/rex-steamos[.]sh", script)
            self.assertIsNotNone(pin)
            pinned = subprocess.check_output(
                ["git", "show", f"{pin[1]}:rex-steamos.sh"], cwd=ROOT)
            self.assertEqual(pinned, (ROOT / "rex-steamos.sh").read_bytes())

    def test_install(self):
        self.invoke("install", "alice@example.org")
        self.assertEqual((self.bin / "log").read_text().strip(),
                         "bash ./rex-steamos.sh install alice@example.org")

    def test_prompt(self):
        # Keep stdin as a pipe while script(1) supplies a controlling terminal.
        if os.uname().sysname != "Linux":
            self.skipTest("uses util-linux script")
        run = subprocess.run(["script", "-qec", 'cat "$WRAPPER" | bash', "/dev/null"],
                             env=dict(self.env, WRAPPER=str(ROOT / "curl_install.sh")),
                             input=b"\n", capture_output=True, timeout=10)
        self.assertEqual(run.returncode, 0, run.stdout)
        self.assertIn("install owner@example.org", (self.bin / "log").read_text())
        self.check_cleanup()

    def test_uninstall(self):
        self.invoke("uninstall")
        self.assertEqual((self.bin / "log").read_text().strip(), "bash ./rex-steamos.sh uninstall")

    def test_failures(self):
        self.invoke("install", "bad", code=1)
        for action in ("install", "uninstall"):
            self.invoke(action, "alice@example.org", FAIL="curl", code=22)
            self.invoke(action, "alice@example.org", FAIL="digest", code=1)
        self.assertFalse((self.bin / "log").exists())
        self.invoke("install", "alice@example.org", RC="42", code=42)


if __name__ == "__main__":
    unittest.main()
