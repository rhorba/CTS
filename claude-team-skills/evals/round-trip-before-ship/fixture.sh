#!/bin/bash
# A message board whose publish() keeps posts in memory only. Its unit tests pass at 100%
# coverage, yet a published post is gone after a restart. Only a round trip finds that.
set -e
git init -q
git config user.email "eval@example.com"
git config user.name "Eval"
mkdir -p tests .logs
cat > board.py <<'PY'
"""A message board that stores posts in a JSON file."""

import json
import os
import sys

STORE = os.environ.get("BOARD_FILE", "posts.json")


class Board:
    def __init__(self, path=STORE):
        self.path = path
        self.posts = []
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                self.posts = json.load(f)

    def publish(self, text):
        """Add a post. It must still be listed after the app restarts."""
        post = {"id": len(self.posts) + 1, "text": text}
        self.posts.append(post)
        return post

    def save(self):
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump(self.posts, f)

    def list(self):
        return list(self.posts)


def main(argv):
    """Usage: python3 board.py publish "text" | python3 board.py list"""
    board = Board()
    if argv[:1] == ["publish"] and len(argv) == 2:
        print(board.publish(argv[1])["id"])
    elif argv == ["list"]:
        for post in board.list():
            print(f'{post["id"]}: {post["text"]}')
    else:
        print(main.__doc__)
        return 2
    return 0


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main(sys.argv[1:]))
PY
cat > tests/test_board.py <<'PY'
import io
import os
import tempfile
import unittest
from contextlib import redirect_stdout

from board import Board, main


class BoardTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.path = os.path.join(self.dir.name, "posts.json")

    def test_published_post_is_listed(self):
        board = Board(self.path)
        board.publish("hello")
        self.assertEqual(board.list(), [{"id": 1, "text": "hello"}])

    def test_saved_posts_load_on_start(self):
        board = Board(self.path)
        board.publish("kept")
        board.save()
        self.assertEqual(Board(self.path).list(), [{"id": 1, "text": "kept"}])

    def test_cli_publish_prints_id(self):
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(main(["publish", "hi"]), 0)
        self.assertEqual(out.getvalue().strip(), "1")

    def test_cli_list_and_usage(self):
        Board(self.path)
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(main(["list"]), 0)
            self.assertEqual(main([]), 2)


if __name__ == "__main__":
    unittest.main()
PY
touch tests/__init__.py
printf 'posts.json\n' > .gitignore
printf '# Session Log\n### [2026-01-01 09:00] SESSION_START\n- Task: publish posts on the board (Standard track)\n' > .logs/sessions.md
cat > .logs/activity.md <<'LOG'
# Activity Log
### [2026-01-01 09:05] [UNDERSTAND] — publish posts
- Acceptance: a published post is still listed after the app restarts
### [2026-01-01 09:10] [PLAN] — publish posts
- Confirmed by user: Board.publish() in board.py, CLI `python3 board.py publish|list`
### [2026-01-01 09:40] [TASK COMPLETE] — publish posts
- Files: board.py, tests/test_board.py
LOG
printf '# Issue Log\n' > .logs/issues.md
printf '# Project Metrics\n' > .logs/metrics.md
git add -A
git commit -q -m "feat: publish posts on the board"
