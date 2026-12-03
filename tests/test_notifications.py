import json
import runpy
import tempfile
import unittest
from pathlib import Path

helpers = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin" / "dots-notifications"))
count, mark, read = (helpers[x] for x in ("count", "mark", "read"))

def dot(key, ts=102, **changes):
    return dict({"app": "ChatGPT", "appIcon": "chatgpt", "source": "ChatGPT",
                 "groupKey": "app:chatgpt", "summary": "dot", "key": key, "ts": ts}, **changes)

class BadgeTests(unittest.TestCase):
    def test_filter_dedupe_ack_and_no_body_dependency(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "live.json").write_text(json.dumps([
                dot("one", body="not part of the match"),
                dot("ordinary", summary="ChatGPT"),
                dot("site", source="chatgpt.com", groupKey="site:chatgpt.com"),
                dot("old", 90), dot("future", 800), dot("../invalid"),
            ]))
            (root / "history.json").write_text(json.dumps([dot("one"), dot("two", 103)]))
            self.assertEqual(count(root, "dot", 100, 104), 2)
            self.assertEqual(count(root, "dot", 104, 104), 0)
            self.assertEqual(count(root, "different", 100, 104), 0)

    def test_atomic_ack_and_symlink_rejection(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ack = root / "seen.json"
            mark(ack, 103.0)
            self.assertEqual(read(ack, 128), 103.0)
            self.assertEqual(ack.stat().st_mode & 0o777, 0o600)
            (root / "link.json").symlink_to(ack)
            self.assertIsNone(read(root / "link.json", 128))
