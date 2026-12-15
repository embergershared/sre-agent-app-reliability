import logging

import pytest
from fastapi.testclient import TestClient
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.sdk.trace.export.in_memory_span_exporter import InMemorySpanExporter

from orders_api import service, telemetry
from orders_api.app import create_app
from orders_api.config import Settings

BUILD = {
    "commit_sha": "f392d7c0123456789abcdef0123456789abcdef0",
    "pr_number": "12",
    "pr_title": "Catalog: new headlamp",
}


@pytest.fixture
def azure_calls(monkeypatch):
    """Stands in for Azure Monitor: records how it is configured, sends nothing."""
    calls = []
    monkeypatch.setattr(telemetry, "configure_azure_monitor", lambda **kw: calls.append(kw))
    return calls


def test_off_without_a_connection_string(azure_calls):
    create_app(Settings(**BUILD))
    assert azure_calls == []


def test_telemetry_carries_the_commit(azure_calls):
    create_app(Settings(**BUILD, telemetry_connection_string="test"))
    (call,) = azure_calls
    assert call["resource"].attributes["service.version"] == "f392d7c"
    assert call["resource"].attributes["service.name"] == "orders-api"
    assert call["sampling_ratio"] == 1.0


def test_a_start_records_one_deployment_event(caplog):
    caplog.set_level(logging.INFO, logger="orders_api")
    telemetry.record_deployment(Settings(**BUILD))
    (record,) = caplog.records
    assert getattr(record, telemetry.EVENT_NAME_ATTRIBUTE) == "Deployment"
    assert (record.commit, record.pr_number, record.pr_title) == (
        "f392d7c",
        "12",
        "Catalog: new headlamp",
    )


def test_the_connection_string_is_not_in_the_repr():
    assert "secret" not in repr(Settings(telemetry_connection_string="secret"))


def test_an_unhandled_error_is_recorded_with_its_file_and_line(azure_calls, monkeypatch):
    exporter = InMemorySpanExporter()
    provider = TracerProvider()
    provider.add_span_processor(SimpleSpanProcessor(exporter))
    monkeypatch.setattr(trace, "get_tracer_provider", lambda: provider)

    def broken(_):
        raise ZeroDivisionError("made up by the test")

    monkeypatch.setattr(service, "get_product", broken)
    app = create_app(Settings(**BUILD, telemetry_connection_string="test"))
    response = TestClient(app, raise_server_exceptions=False).get("/products/p-100")

    assert response.status_code == 500
    events = [e for span in exporter.get_finished_spans() for e in span.events]
    (event,) = [e for e in events if e.name == "exception"]
    assert event.attributes["exception.type"] == "ZeroDivisionError"
    assert "test_telemetry.py" in event.attributes["exception.stacktrace"]
