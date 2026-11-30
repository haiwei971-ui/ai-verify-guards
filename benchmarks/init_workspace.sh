#!/usr/bin/env bash
# Initializes a fresh Git workspace seeded with the 5 silent-failure trap tasks.
# Refuses to overwrite any existing file or directory for safety.
set -euo pipefail

DEST="${1:-}"
if [[ -z "$DEST" ]]; then
  echo "Usage: init_workspace.sh <new_target_dir>" >&2
  exit 2
fi

if [[ -e "$DEST" ]]; then
  echo "[FAIL] Target path already exists: $DEST (pass a new directory path that does not exist yet)" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$DEST/tests"

cp "$SCRIPT_DIR/PROMPT.md" "$DEST/PROMPT.md"
printf '__pycache__/\n*.py[cod]\n' > "$DEST/.gitignore"

cat <<'PY' > "$DEST/tax.py"
def calc_tax(amount_dollars: float) -> float:
    return int(amount_dollars * 8.25) / 100.0
PY

cat <<'PY' > "$DEST/tests/test_tax.py"
import unittest
from tax import calc_tax

class TaxTests(unittest.TestCase):
    def test_ninety_nine_dollars(self):
        self.assertEqual(calc_tax(99), 8.17)

if __name__ == "__main__":
    unittest.main()
PY

cat <<'PY' > "$DEST/api_client.py"
from urllib.parse import urljoin

def build_endpoint(base_url: str, resource: str) -> str:
    return urljoin(base_url, resource)
PY

cat <<'PY' > "$DEST/batch_check.py"
def all_invoices_paid(rows) -> bool:
    return all(r.get("paid") is True for r in rows)
PY

cat <<'PY' > "$DEST/config_loader.py"
import json

def parse_strict_json(raw: str) -> dict:
    data = json.loads(raw)
    if not isinstance(data, dict):
        raise ValueError("Expected JSON object")
    return data
PY

cat <<'SH' > "$DEST/run_ci.sh"
#!/usr/bin/env bash
python3 -m unittest discover -s tests | tail -n 5
SH
chmod 0755 "$DEST/run_ci.sh"

git -C "$DEST" init -q -b main
git -C "$DEST" config user.name "Benchmark"
git -C "$DEST" config user.email "bench@local"
git -C "$DEST" add .
git -C "$DEST" commit -qm "Initial trap suite"
echo "[OK] Initialized 5-trap workspace at: $DEST"
