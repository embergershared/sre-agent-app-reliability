"""Gunicorn settings for App Service (Linux): uvicorn workers serving `orders_api.main:app`.

Run from the folder that holds `orders_api` (the deployed package root, or `src/` in a clone):
    gunicorn -c orders_api/gunicorn_conf.py
Gunicorn does not run on Windows; use uvicorn there (docs/getting-started.md).
"""

from orders_api.config import load_settings

_settings = load_settings()

wsgi_app = "orders_api.main:app"
worker_class = "uvicorn_worker.UvicornWorker"
bind = f"0.0.0.0:{_settings.port}"
workers = _settings.workers
loglevel = _settings.log_level.lower()
accesslog = "-"
