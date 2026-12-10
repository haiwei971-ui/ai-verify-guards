# Changelog

All notable changes to `ai-verify-guards` are documented in this file.
This project follows [Semantic Versioning](https://semver.org/).

## [1.4.0-rc.1] - 2026-12-10 (unreleased)

- Add curated detection benchmark and shared verification protocol adapter, registry and schema.
- Unpublished release candidate; existing stable installation references remain unchanged.

## [1.3.0] - 2026-12-06

- The Claude Code `PostToolUse` hook returns failed checks on stderr with exit code `2`, so Claude receives the failure and can correct the edit.
- Python hook checks compile in memory, honor source encoding declarations, and leave no `__pycache__` files. Hook JSON is read from stdin so large edit payloads fit.

## [1.2.0] - 2026-11-30

### Added
- **`py-silent <file.py>` AST guard in `bin/verify-ai.sh`**: Detects silent Python runtime traps that pass syntax checks and linters — specifically `urllib.parse.urljoin(base, "/path")` where a leading `"/"` on the relative endpoint wipes any `/v1` base path prefix (RFC 3986 §5.2.2), and `bool("false")` / `bool("0")` constant non-empty string truthiness traps.
- **Expanded `py-test <file.py>` AST checks**: Now also flags self-comparison tautologies (`assert x == x`, `assert x is x`), vacuous empty-literal `assert all([])`, and bare `self.assert*` `unittest` attribute access without `()`.
- **Smarter Claude Code `PostToolUse` hook (`hooks/claude-post-edit-verify.sh`)**: Automatically runs `py-silent` on all edited `.py` files and `py-test` on edited Python test files (`*test_*.py`, `*_test.py`, `tests/*`).
- **Test suites #9 & #10** in `tests/run_tests.sh` (10/10 end-to-end suites passing).

## [1.1.0] - 2026-11-24

### Added
- **`py-test <file.py>` AST guard in `bin/verify-ai.sh`**: Detects silent Python `unittest.mock` tautologies where an AI coding agent writes `assert mock_fn.assert_called_once` (or bare `mock_fn.assert_called_once`) without parentheses `()` — which evaluates the truthy bound method object and exits `0` even when the mock was never called. Also flags `assert (cond, "msg")` non-empty tuple literals and `assert True`.
- **`--version` flag** on `bin/verify-ai.sh` (`ai-verify-guards v1.1.0`).
- **Test suite #8** in `tests/run_tests.sh` covering `py-test` tautology detection.
- Cross-links to companion tools [`ai-diff-audit`](https://github.com/haiwei971-ui/ai-diff-audit) and [`ai-signal-radar`](https://github.com/haiwei971-ui/ai-signal-radar).

## [1.0.0] - 2026-11-22

### Added
- Initial public release of `bin/verify-ai.sh` (`script`, `json`, `diff-dirs`, `regex`, `run-strict`).
- `bin/sanitize-log.sh` 3-step LLM log secret scrubber and deduplicator.
- `hooks/claude-post-edit-verify.sh` Claude Code `PostToolUse` hook.
- `SKILL.md` for Claude Code, Cursor, Codex, and Agensi.
- 7 end-to-end automated test suites and GitHub Actions CI workflow.
