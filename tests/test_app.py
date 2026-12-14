import pytest
from fastapi.testclient import TestClient

from orders_api.app import create_app
from orders_api.config import Settings


@pytest.fixture
def client():
    settings = Settings(
        commit_sha="f392d7c0123456789abcdef0123456789abcdef0",
        pr_number="12",
        pr_title="Catalog: new headlamp",
    )
    return TestClient(create_app(settings))


def test_root_and_health(client):
    assert client.get("/").json() == {"service": "orders-api", "version": "f392d7c"}
    assert client.get("/health").json() == {"status": "ok"}


def test_version_shows_the_build(client):
    assert client.get("/version").json() == {
        "commit": "f392d7c",
        "pr_number": "12",
        "pr_title": "Catalog: new headlamp",
    }


def test_products(client):
    products = client.get("/products").json()
    assert len(products) == 5
    assert client.get("/products/p-102").json()["name"] == "Headlamp 400 lm"
    assert client.get("/products/p-999").status_code == 404


def test_price(client):
    body = client.get("/prices/p-100", params={"quantity": 10, "currency": "EUR"}).json()
    assert body["total"] == "777.86"
    assert client.get("/prices/p-100", params={"currency": "XYZ"}).status_code == 400
    assert client.get("/prices/p-100", params={"quantity": 0}).status_code == 422


def test_order_round_trip(client):
    created = client.post(
        "/orders", json={"currency": "USD", "lines": [{"product_id": "p-101", "quantity": 2}]}
    )
    assert created.status_code == 201
    order = created.json()
    assert order["total"] == "49.00"
    assert client.get(f"/orders/{order['id']}").json() == order
    assert client.get("/orders/nope").status_code == 404


def test_order_errors(client):
    too_many = {"lines": [{"product_id": "p-103", "quantity": 1000}]}
    assert client.post("/orders", json=too_many).status_code == 409
    assert client.post("/orders", json={"lines": []}).status_code == 422
