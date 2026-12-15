#!/bin/sh
# App Service startup command (appCommandLine "sh startup.sh"), run from the package root
# (/home/site/wwwroot). The package holds the app (orders_api/) and its dependencies
# (packages/), installed in CI: App Service builds nothing.
set -eu
cd "$(dirname "$0")"
export PYTHONPATH="$PWD/packages:$PWD"
exec python -m gunicorn -c orders_api/gunicorn_conf.py
