#!/usr/bin/env bash
# verify-ai.sh — Shell-level verification guards for AI coding agent output.
# Trust the shell, not the summary.

set -euo pipefail

VERSION="1.4.0-rc.1"

usage() {
  cat <<EOF
ai-verify-guards v${VERSION}
Usage: verify-ai.sh <command> [args...]

Commands:
  script <file>                       Check shell syntax (bash -n) and hidden CRLF (\r) endings
  json <file>                         Validate strict JSON (rejects syntax errors, NaN, Infinity)
  py-test <file.py>                   Catch Python test tautologies (mock parens, self-compare, empty all(), assert tuple)
  py-silent <file.py>                 Catch silent Python runtime traps (urljoin leading "/" wipe, bool("false"))
  diff-dirs <src_dir> <dst_dir>       List files present in src_dir but missing from dst_dir
  regex <pattern> [flags]             Test regex with --must-match <str> and --must-reject <str>
  run-strict <shell_command>          Run a command under 'set -o pipefail' so pipes cannot mask failures
  --version                           Print version
EOF
}

cmd_script() {
  local target="${1:-}"
  if [[ -z "$target" || ! -f "$target" ]]; then
    echo "[FAIL] File not found: ${target:-<missing>}" >&2
    return 2
  fi

  local failed=0
  if LC_ALL=C grep -q $'\r' "$target"; then
    echo "[FAIL] Hidden CRLF (\\r) line endings detected in: $target" >&2
    echo "       Fix: tr -d '\\r' < \"$target\" > \"${target}.clean\" && mv \"${target}.clean\" \"$target\"" >&2
    failed=1
  fi

  if ! bash -n "$target"; then
    echo "[FAIL] Bash syntax check failed for: $target" >&2
    failed=1
  fi

  if [[ "$failed" -ne 0 ]]; then
    return 1
  fi
  echo "[PASS] Script syntax & line endings clean: $target"
}

cmd_json() {
  local target="${1:-}"
  if [[ -z "$target" || ! -f "$target" ]]; then
    echo "[FAIL] JSON file not found: ${target:-<missing>}" >&2
    return 2
  fi

  python3 - "$target" <<'PY'
import json, sys

path = sys.argv[1]
def reject_constant(val):
    raise ValueError(f"Non-standard JSON constant not allowed: {val}")

try:
    with open(path, "r", encoding="utf-8") as fh:
        json.load(fh, parse_constant=reject_constant)
except Exception as exc:
    print(f"[FAIL] Invalid strict JSON ({path}): {exc}", file=sys.stderr)
    sys.exit(1)

print(f"[PASS] Strict JSON valid: {path}")
PY
}

cmd_py_test() {
  local target="${1:-}"
  if [[ -z "$target" || ! -f "$target" ]]; then
    echo "[FAIL] Python file not found: ${target:-<missing>}" >&2
    return 2
  fi

  python3 - "$target" <<'PY'
import ast, sys, tokenize

path = sys.argv[1]
try:
    with tokenize.open(path) as source_file:
        source = source_file.read()
    tree = ast.parse(source, filename=path)
except SyntaxError as exc:
    print(f"[FAIL] Python syntax error in {path}:{exc.lineno}: {exc.msg}", file=sys.stderr)
    sys.exit(1)
except (OSError, UnicodeError) as exc:
    print(f"[FAIL] Could not read Python source {path}: {exc}", file=sys.stderr)
    sys.exit(2)

MOCK_METHODS = {
    "assert_called",
    "assert_called_once",
    "assert_called_with",
    "assert_called_once_with",
    "assert_any_call",
    "assert_has_calls",
    "assert_not_called",
    "assert_awaited",
    "assert_awaited_once",
    "assert_awaited_with",
    "assert_awaited_once_with",
    "assert_any_await",
    "assert_has_awaits",
    "assert_not_awaited",
}

issues = []
for node in ast.walk(tree):
    if isinstance(node, ast.Assert):
        t = node.test
        if isinstance(t, ast.Attribute) and (t.attr in MOCK_METHODS or t.attr.startswith("assert")):
            issues.append(
                f"{path}:{node.lineno}: Tautological assertion 'assert ...{t.attr}' without '()' (bound method is always truthy)"
            )
        elif isinstance(t, ast.Tuple) and len(t.elts) > 0:
            issues.append(
                f"{path}:{node.lineno}: Tautological 'assert (...)' on non-empty tuple literal (always truthy in Python)"
            )
        elif isinstance(t, ast.Constant) and t.value is True:
            issues.append(f"{path}:{node.lineno}: Tautological 'assert True' checks nothing")
        elif (
            isinstance(t, ast.Compare)
            and len(t.ops) == 1
            and isinstance(t.ops[0], (ast.Eq, ast.Is))
            and ast.dump(t.left) == ast.dump(t.comparators[0])
        ):
            issues.append(
                f"{path}:{node.lineno}: Self-comparison tautology 'assert x == x' / 'assert x is x' checks nothing"
            )
        elif (
            isinstance(t, ast.Call)
            and isinstance(t.func, ast.Name)
            and t.func.id == "all"
            and len(t.args) == 1
            and isinstance(t.args[0], (ast.List, ast.Tuple, ast.Set, ast.Dict))
            and len(getattr(t.args[0], "elts", getattr(t.args[0], "keys", []))) == 0
        ):
            issues.append(
                f"{path}:{node.lineno}: Vacuous 'assert all([])' on empty literal always returns True"
            )
    elif isinstance(node, ast.Expr) and isinstance(node.value, ast.Attribute):
        attr = node.value.attr
        if attr in MOCK_METHODS or (
            isinstance(node.value.value, ast.Name)
            and node.value.value.id == "self"
            and attr.startswith("assert")
        ):
            issues.append(
                f"{path}:{node.lineno}: Bare '{attr}' attribute access without '()' never invokes the assertion"
            )

if issues:
    for item in issues:
        print(f"[FAIL] {item}", file=sys.stderr)
    sys.exit(1)

print(f"[PASS] Python syntax & assertion tautology checks clean: {path}")
PY
}

cmd_py_silent() {
  local target="${1:-}"
  if [[ -z "$target" || ! -f "$target" ]]; then
    echo "[FAIL] Python file not found: ${target:-<missing>}" >&2
    return 2
  fi

  python3 - "$target" <<'PY'
import ast, sys, tokenize

path = sys.argv[1]
try:
    with tokenize.open(path) as source_file:
        source = source_file.read()
    tree = ast.parse(source, filename=path)
except SyntaxError as exc:
    print(f"[FAIL] Python syntax error in {path}:{exc.lineno}: {exc.msg}", file=sys.stderr)
    sys.exit(1)
except (OSError, UnicodeError) as exc:
    print(f"[FAIL] Could not read Python source {path}: {exc}", file=sys.stderr)
    sys.exit(2)

FALSY_LOOKING_STRINGS = {"false", "0", "no", "off", "none", "null"}
issues = []

for node in ast.walk(tree):
    if not isinstance(node, ast.Call):
        continue
    func_name = ""
    if isinstance(node.func, ast.Name):
        func_name = node.func.id
    elif isinstance(node.func, ast.Attribute):
        func_name = node.func.attr

    if func_name == "urljoin" and len(node.args) >= 2:
        arg2 = node.args[1]
        if (
            isinstance(arg2, ast.Constant)
            and isinstance(arg2.value, str)
            and arg2.value.startswith("/")
            and not arg2.value.startswith("//")
            and len(arg2.value) > 1
        ):
            issues.append(
                f"{path}:{node.lineno}: urljoin(..., {arg2.value!r}) starts with '/' which wipes any base URL path prefix like '/v1' (RFC 3986)"
            )
    elif (
        isinstance(node.func, ast.Name)
        and node.func.id == "bool"
        and len(node.args) == 1
        and isinstance(node.args[0], ast.Constant)
        and isinstance(node.args[0].value, str)
        and node.args[0].value.strip().lower() in FALSY_LOOKING_STRINGS
    ):
        issues.append(
            f"{path}:{node.lineno}: bool({node.args[0].value!r}) evaluates to True because any non-empty string is truthy in Python"
        )

if issues:
    for item in issues:
        print(f"[FAIL] {item}", file=sys.stderr)
    sys.exit(1)

print(f"[PASS] Python silent runtime trap checks clean: {path}")
PY
}

cmd_diff_dirs() {
  local src="${1:-}"
  local dst="${2:-}"
  if [[ ! -d "$src" || ! -d "$dst" ]]; then
    echo "[FAIL] Both arguments must be existing directories: src='$src' dst='$dst'" >&2
    return 2
  fi

  local missing
  missing="$(comm -23 <(cd "$src" && find . -type f | sort) <(cd "$dst" && find . -type f | sort))"
  if [[ -n "$missing" ]]; then
    echo "[FAIL] Files present in '$src' but missing from '$dst':" >&2
    printf '%s\n' "$missing" >&2
    return 1
  fi

  echo "[PASS] Every file in '$src' exists in '$dst'"
}

cmd_regex() {
  local pattern="${1:-}"
  if [[ -z "$pattern" ]]; then
    echo "[FAIL] Missing regex pattern" >&2
    return 2
  fi
  shift

  local -a must_match=()
  local -a must_reject=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --must-match)
        must_match+=("${2:-}")
        shift 2
        ;;
      --must-reject)
        must_reject+=("${2:-}")
        shift 2
        ;;
      *)
        echo "[FAIL] Unknown flag: $1" >&2
        return 2
        ;;
    esac
  done

  python3 - "$pattern" "${#must_match[@]}" "${must_match[@]}" "${must_reject[@]}" <<'PY'
import re, sys

pattern = sys.argv[1]
n_match = int(sys.argv[2])
must_match = sys.argv[3 : 3 + n_match]
must_reject = sys.argv[3 + n_match :]

try:
    rx = re.compile(pattern)
except re.error as exc:
    print(f"[FAIL] Invalid regex: {exc}", file=sys.stderr)
    sys.exit(2)

errors = []
for s in must_match:
    if rx.search(s) is None:
        errors.append(f"Expected MATCH, got none: {s!r}")
for s in must_reject:
    if rx.search(s) is not None:
        errors.append(f"Expected REJECT, but matched: {s!r}")

if errors:
    for err in errors:
        print(f"[FAIL] {err}", file=sys.stderr)
    sys.exit(1)

print(f"[PASS] Regex verified ({len(must_match)} matched, {len(must_reject)} rejected)")
PY
}

cmd_run_strict() {
  local raw_cmd="${1:-}"
  if [[ -z "$raw_cmd" ]]; then
    echo "[FAIL] Missing shell command to execute" >&2
    return 2
  fi

  if bash -o pipefail -c "$raw_cmd"; then
    echo "[PASS] Strict pipeline exited 0"
  else
    local code=$?
    echo "[FAIL] Strict pipeline failed with exit code $code" >&2
    return "$code"
  fi
}

main() {
  local sub="${1:-}"
  if [[ -z "$sub" || "$sub" == "-h" || "$sub" == "--help" ]]; then
    usage
    exit 0
  fi
  if [[ "$sub" == "-v" || "$sub" == "--version" ]]; then
    echo "ai-verify-guards v${VERSION}"
    exit 0
  fi
  shift

  case "$sub" in
    script)     cmd_script "$@" ;;
    json)       cmd_json "$@" ;;
    py-test)    cmd_py_test "$@" ;;
    py-silent)  cmd_py_silent "$@" ;;
    diff-dirs)  cmd_diff_dirs "$@" ;;
    regex)      cmd_regex "$@" ;;
    run-strict) cmd_run_strict "$@" ;;
    *)
      echo "[FAIL] Unknown command: $sub" >&2
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
