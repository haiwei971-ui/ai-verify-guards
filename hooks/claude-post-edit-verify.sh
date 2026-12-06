#!/usr/bin/env bash
# claude-post-edit-verify.sh — Drop-in Claude Code PostToolUse hook.
# Reads hook JSON payload from stdin, extracts tool_input.file_path, and
# verifies .sh / .py / .json files automatically.

set -euo pipefail

FILE_PATH="$(python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    ti = data.get("tool_input") or {}
    path = ti.get("file_path") or ti.get("path")
    if isinstance(path, str):
        print(path)
except (AttributeError, ValueError):
    pass
' || exit 2)" || exit 2

if [[ -z "$FILE_PATH" || ! -f "$FILE_PATH" ]]; then
  exit 0
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERIFIER="${SCRIPT_DIR}/../bin/verify-ai.sh"

# Claude Code feeds PostToolUse stderr back to the model on exit 2.
verify() {
  "$@" || exit 2
}

case "$FILE_PATH" in
  *.sh)
    verify bash "$VERIFIER" script "$FILE_PATH"
    ;;
  *.json)
    verify bash "$VERIFIER" json "$FILE_PATH"
    ;;
  *.py)
    verify python3 -c '
from pathlib import Path
import sys

path = Path(sys.argv[1])
try:
    compile(path.read_bytes(), str(path), "exec")
except (OSError, SyntaxError, ValueError) as exc:
    print(f"[FAIL] Python compile check failed: {exc}", file=sys.stderr)
    sys.exit(1)
' "$FILE_PATH"
    verify bash "$VERIFIER" py-silent "$FILE_PATH"
    case "$FILE_PATH" in
      *test_*.py|*_test.py|*/tests/*|tests/*)
        verify bash "$VERIFIER" py-test "$FILE_PATH"
        ;;
    esac
    echo "[PASS] Python syntax & guard checks valid: $FILE_PATH"
    ;;
  *)
    exit 0
    ;;
esac
