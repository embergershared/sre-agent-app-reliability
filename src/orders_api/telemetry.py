"""Telemetry to Application Insights: requests, exceptions, logs, and the deployment event.

Set up once per process, so once per gunicorn worker (each one imports `orders_api.main`). Off
when there is no connection string: a local run and the tests send nothing.
"""

import logging

from azure.monitor.opentelemetry import configure_azure_monitor
from fastapi import FastAPI
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.sdk.resources import SERVICE_NAME, SERVICE_VERSION, Resource

from orders_api.config import Settings

logger = logging.getLogger(__name__)

APP_LOGGER = "orders_api"
DEPLOYMENT_EVENT = "Deployment"
KEEP_EVERY_TRACE = 1.0

# A log record with this attribute lands in `customEvents` under that name:
# https://learn.microsoft.com/azure/azure-monitor/app/opentelemetry-add-modify#collect-custom-telemetry
EVENT_NAME_ATTRIBUTE = "microsoft.custom_event.name"


def configure_telemetry(app: FastAPI, settings: Settings, service_name: str) -> bool:
    """Send the app's telemetry, stamped with the build's commit; False when it is off."""
    if not settings.telemetry_connection_string:
        return False
    # The exporter logs each call it makes at INFO: noise in the app's own logs.
    logging.getLogger("azure").setLevel(logging.WARNING)
    configure_azure_monitor(
        connection_string=settings.telemetry_connection_string,
        logger_name=APP_LOGGER,
        resource=Resource.create(
            {SERVICE_NAME: service_name, SERVICE_VERSION: settings.commit_short}
        ),
        # The default keeps 5 traces per second: a failed request could be dropped.
        sampling_ratio=KEEP_EVERY_TRACE,
        # Instrumented below instead, on the app itself: the distro replaces the class in the
        # fastapi module, which an app that already imported FastAPI doesn't see.
        instrumentation_options={"fastapi": {"enabled": False}},
    )
    FastAPIInstrumentor.instrument_app(app, exclude_spans=["receive", "send"])
    return True


def record_deployment(settings: Settings) -> None:
    """Say which build this process runs: one `Deployment` event per worker start."""
    logger.info(
        "Deployment",
        extra={
            EVENT_NAME_ATTRIBUTE: DEPLOYMENT_EVENT,
            "commit": settings.commit_short,
            "pr_number": settings.pr_number,
            "pr_title": settings.pr_title,
        },
    )
