# orders-api: rules for contributors and coding agents

## The app

- `src/orders_api`: FastAPI. `app.py` (routes and error mapping), `service.py` (business logic in
  named functions), `catalog.py` (in-memory data), `config.py` (every setting), `main.py` (the `app`
  object), `gunicorn_conf.py` and `src/startup.sh` (how App Service runs it).
- `tests/`: pytest, offline. `infra/`: Bicep. `.github/workflows/`: CI and deploys.

## How to work

- Every change goes through a pull request that links its issue (`Fixes #<issue>`).
- A bug fix comes with a regression test that fails before the fix and passes after it.
- Keep changes to what the issue asks; follow the existing code and its tests.
- Run before pushing: `python -m ruff check .`, `python -m ruff format --check .`, `python -m pytest -q`.
- Python packages come only from `https://packagefeedproxy.microsoft.io/pypi/simple/`, locked with
  hashes in `requirements*.lock`. Don't add a package unless the issue needs one.
- Logging: the `logging` module, standard levels, never `print`.
- Commit references people read use the short hash (7 characters).
- No secrets or identifiers (tenant, subscription, client ids, resource names) in code, logs or
  pull requests.
