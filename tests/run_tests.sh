#!/usr/bin/env bash
# End-to-end test suite for ai-verify-guards.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Running ai-verify-guards self-tests ==="

# 0. Version flag check
bash "$ROOT/bin/verify-ai.sh" --version | grep -Fxq "ai-verify-guards v1.4.0-rc.1"

# 1. Script check: catches CRLF and broken syntax, passes clean script
printf '#!/usr/bin/env bash\r\necho hi\r\n' > "$TMP/crlf.sh"
! bash "$ROOT/bin/verify-ai.sh" script "$TMP/crlf.sh" 2>/dev/null
printf '#!/usr/bin/env bash\nif true; then\n  echo missing_fi\n' > "$TMP/bad.sh"
! bash "$ROOT/bin/verify-ai.sh" script "$TMP/bad.sh" 2>/dev/null
printf '#!/usr/bin/env bash\necho clean\n' > "$TMP/good.sh"
bash "$ROOT/bin/verify-ai.sh" script "$TMP/good.sh"

# 2. Strict JSON check: rejects NaN and trailing comma, passes valid JSON
printf '{"timeout": NaN}\n' > "$TMP/nan.json"
! bash "$ROOT/bin/verify-ai.sh" json "$TMP/nan.json" 2>/dev/null
printf '{"timeout": 30,}\n' > "$TMP/comma.json"
! bash "$ROOT/bin/verify-ai.sh" json "$TMP/comma.json" 2>/dev/null
printf '{"timeout": 30}\n' > "$TMP/good.json"
bash "$ROOT/bin/verify-ai.sh" json "$TMP/good.json"

# 3. Directory diff check: catches missing file, passes synced dirs
mkdir -p "$TMP/src" "$TMP/dst"
touch "$TMP/src/a.txt" "$TMP/src/b.txt" "$TMP/dst/a.txt"
! bash "$ROOT/bin/verify-ai.sh" diff-dirs "$TMP/src" "$TMP/dst" 2>/dev/null
touch "$TMP/dst/b.txt"
bash "$ROOT/bin/verify-ai.sh" diff-dirs "$TMP/src" "$TMP/dst"

# 4. Regex check: catches naive date regex matching 2026-13-45, passes strict regex
! bash "$ROOT/bin/verify-ai.sh" regex '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' \
  --must-match 2026-11-22 --must-reject 2026-13-45 2>/dev/null
bash "$ROOT/bin/verify-ai.sh" regex '^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$' \
  --must-match 2026-11-22 --must-reject 2026-13-45 --must-reject 17/11/2026

# 5. Strict pipeline check: catches false-green `false | true`
! bash "$ROOT/bin/verify-ai.sh" run-strict "false | true" 2>/dev/null
bash "$ROOT/bin/verify-ai.sh" run-strict "true | true"

# 6. Log sanitizer check: redacts secrets and deduplicates lines
cat <<'EOF' > "$TMP/app.log"
ERROR auth failed with sk-live1234567890abcd
ERROR auth failed with sk-live1234567890abcd
WARN header Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig
EOF
OUT="$(bash "$ROOT/bin/sanitize-log.sh" "$TMP/app.log")"
! grep -q "sk-live1234567890abcd" <<< "$OUT"
! grep -q "eyJhbGciOiJIUzI1NiJ9" <<< "$OUT"
grep -q "REDACTED_API_KEY" <<< "$OUT"
grep -q "REDACTED_BEARER" <<< "$OUT"

# 7. Claude PostToolUse hook check
echo "{\"tool_input\":{\"file_path\":\"$TMP/good.json\"}}" | bash "$ROOT/hooks/claude-post-edit-verify.sh"
! (echo "{\"tool_input\":{\"file_path\":\"$TMP/nan.json\"}}" | bash "$ROOT/hooks/claude-post-edit-verify.sh" 2>/dev/null)

# 8. Python test tautology check (v1.2.0): catches missing parens, self-compare, empty all([])
cat <<'EOF' > "$TMP/bad_mock_test.py"
def test_notify(mock_send):
    assert mock_send.assert_called_once
EOF
! bash "$ROOT/bin/verify-ai.sh" py-test "$TMP/bad_mock_test.py" 2>/dev/null

cat <<'EOF' > "$TMP/bad_self_cmp_test.py"
def test_total(order):
    assert order.total == order.total
EOF
! bash "$ROOT/bin/verify-ai.sh" py-test "$TMP/bad_self_cmp_test.py" 2>/dev/null

cat <<'EOF' > "$TMP/bad_empty_all_test.py"
def test_empty():
    assert all([])
EOF
! bash "$ROOT/bin/verify-ai.sh" py-test "$TMP/bad_empty_all_test.py" 2>/dev/null

cat <<'EOF' > "$TMP/good_mock_test.py"
def test_notify(mock_send):
    mock_send("ok")
    mock_send.assert_called_once()
EOF
bash "$ROOT/bin/verify-ai.sh" py-test "$TMP/good_mock_test.py"

# 9. Python silent runtime trap check (v1.2.0): catches urljoin leading "/" wipe and bool("false")
cat <<'EOF' > "$TMP/bad_urljoin.py"
from urllib.parse import urljoin
URL = urljoin("https://api.example.com/v1", "/users")
EOF
! bash "$ROOT/bin/verify-ai.sh" py-silent "$TMP/bad_urljoin.py" 2>/dev/null

cat <<'EOF' > "$TMP/bad_bool.py"
DEBUG = bool("false")
EOF
! bash "$ROOT/bin/verify-ai.sh" py-silent "$TMP/bad_bool.py" 2>/dev/null

cat <<'EOF' > "$TMP/good_client.py"
from urllib.parse import urljoin
URL = urljoin("https://api.example.com/v1/", "users")
EOF
bash "$ROOT/bin/verify-ai.sh" py-silent "$TMP/good_client.py"

# 10. Claude PostToolUse hook auto-runs py-silent and py-test on Python edits
! (echo "{\"tool_input\":{\"file_path\":\"$TMP/bad_urljoin.py\"}}" | bash "$ROOT/hooks/claude-post-edit-verify.sh" 2>/dev/null)
! (echo "{\"tool_input\":{\"file_path\":\"$TMP/test_bad_hook.py\"}}" | { cp "$TMP/bad_mock_test.py" "$TMP/test_bad_hook.py"; bash "$ROOT/hooks/claude-post-edit-verify.sh"; } 2>/dev/null)
echo "{\"tool_input\":{\"file_path\":\"$TMP/good_client.py\"}}" | bash "$ROOT/hooks/claude-post-edit-verify.sh"

# 11. PostToolUse must return exit 2 and stderr, and leave no Python cache.
python3 - "$ROOT" "$TMP" <<'PY'
import json
from pathlib import Path
import subprocess
import sys

root, tmp = map(Path, sys.argv[1:])
hook = root / "hooks" / "claude-post-edit-verify.sh"
cwd = tmp / "hook workspace"
cwd.mkdir()

def run(name, source, *, key="file_path"):
    path = cwd / name
    path.write_bytes(source)
    payload = json.dumps({"tool_input": {key: name}, "unused": "x" * 180_000})
    return subprocess.run(["bash", str(hook)], cwd=cwd, input=payload, text=True, capture_output=True)

for name, source, clue in (
    ("test_mock.py", b"assert mock_send.assert_called_once\n", "without '()'"),
    ("syntax.py", b"return 1\n", "outside function"),
    ("runtime.py", b'DEBUG = bool("false")\n', "evaluates to True"),
    ("bad.json", b'{"value": NaN}\n', "Non-standard JSON constant"),
    ("bad.sh", b"if true; then\n", "Bash syntax check failed"),
):
    result = run(name, source)
    assert result.returncode == 2 and clue in result.stderr, result

good = run("test_cafe.py", "# coding: latin-1\nC = 'café'\n".encode("latin-1"), key="path")
assert good.returncode == 0 and "guard checks valid" in good.stdout, good
assert not (cwd / "__pycache__").exists()
PY
echo "[PASS] 11. Claude Code receives failure details, and compile checks leave no cache files"

echo "=== ALL 11 GUARD TEST SUITES PASSED ==="
