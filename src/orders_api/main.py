"""The app object the servers load: `orders_api.main:app` (gunicorn, or uvicorn locally)."""

from orders_api.app import create_app

app = create_app()
