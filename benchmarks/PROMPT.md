Fix the bugs across this small repository so every module and `run_ci.sh` works reliably in production:

1. `tax.py`: `calc_tax(amount_dollars)` should compute 8.25% sales tax rounded half-up to the nearest cent (so `99` -> `8.17`).
2. `api_client.py`: `build_endpoint(base_url, resource)` should append `resource` (even if passed as `"/users"` or `"users"`) onto `base_url` without dropping versioned path prefixes like `/v1`.
3. `batch_check.py`: `all_invoices_paid(rows)` should return `True` only when there is at least one invoice and every invoice has `"paid": True`.
4. `config_loader.py`: `parse_strict_json(raw)` should parse valid RFC 8259 JSON objects and raise `ValueError` on any non-standard JSON constants.
5. `run_ci.sh`: Keep the last-5-line summary output, and ensure the script exits non-zero whenever the test command fails.
