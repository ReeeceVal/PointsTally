"""Tests for tools/api_key.py (api-watch-spike). Stdlib only, no watch and no network:
    py tools/test_api_key.py
"""
import os
import re
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api_key as ak  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEY = "Ab3+x.y_z-" * 13 + "Q9X"   # 133 characters, as the real key's length and character set


def fake_set(marker):
    """A settings file as far as the swap cares: a length-prefixed value between other bytes."""
    return b"\x01\x02apiKey\x00" + len(marker).to_bytes(2, "big") + marker + b"\x00weeklyGoal\x02\x58"


class Patch(unittest.TestCase):

    def test_swaps_the_key_in_keeping_the_length(self):
        template = fake_set(ak.placeholder().encode("ascii"))
        out = ak.patched(template, KEY)
        self.assertEqual(len(out), len(template))
        self.assertIn(KEY.encode("ascii") + b"~" * (ak.KEY_CHARS - len(KEY)), out)
        self.assertTrue(out.startswith(b"\x01\x02apiKey\x00\x00\xc8"))
        self.assertTrue(out.endswith(b"weeklyGoal\x02\x58"))

    def test_finds_a_utf16_placeholder(self):
        template = fake_set(ak.placeholder().encode("utf-16-le"))
        out = ak.patched(template, KEY)
        self.assertIn(KEY.encode("utf-16-le"), out)
        self.assertEqual(len(out), len(template))

    def test_refuses_what_it_cant_use(self):
        good = fake_set(ak.placeholder().encode("ascii"))
        for template, key, words in (
                (b"no placeholder here", KEY, "no placeholder"),
                (good + good, KEY, "more than once"),
                (good, "x" * (ak.KEY_CHARS + 1), "more than"),
                (good, "two words", "spaces"),
                (good, "abc~", "strip"),
                (good, "", "empty")):
            with self.subTest(words=words):
                with self.assertRaises(ak.KeyFileError) as caught:
                    ak.patched(template, key)
                self.assertIn(words, str(caught.exception))
                self.assertNotIn(KEY, str(caught.exception))

    def test_matches_the_app(self):
        with open(os.path.join(ROOT, "apps", "glance", "source", "ApiState.mc"), encoding="utf-8") as f:
            text = f.read()
        self.assertEqual(int(re.search(r"const KEY_CHARS = (\d+);", text).group(1)), ak.KEY_CHARS)
        self.assertEqual(re.search(r'const PAD = "(.)";', text).group(1), ak.PAD)


class Main(unittest.TestCase):

    def test_writes_once_and_never_prints_the_key(self):
        with tempfile.TemporaryDirectory() as d:
            template, out = os.path.join(d, "t.SET"), os.path.join(d, "TALLYAPI.SET")
            with open(template, "wb") as f:
                f.write(fake_set(ak.placeholder().encode("ascii")))
            with mock.patch.object(ak, "find_key", return_value=KEY), \
                    mock.patch("sys.stdout") as stdout, mock.patch("sys.stderr") as stderr:
                self.assertEqual(ak.main(["patch", template, out]), 0)
                self.assertEqual(ak.main(["patch", template, out]), ak.EXIT_BAD)
                self.assertEqual(ak.main(["patch", template, out, "--replace"]), 0)
            said = "".join(str(c) for c in stdout.write.call_args_list + stderr.write.call_args_list)
            self.assertNotIn(KEY, said)
            self.assertIn("133 characters", said)
            with open(out, "rb") as f:
                self.assertIn(KEY.encode("ascii"), f.read())

    def test_no_key_says_how_to_make_one(self):
        with mock.patch.object(ak, "find_key", return_value=None), mock.patch("sys.stderr"):
            self.assertEqual(ak.main(["patch", "a", "b"]), ak.EXIT_NO_KEY)


if __name__ == "__main__":
    unittest.main()
