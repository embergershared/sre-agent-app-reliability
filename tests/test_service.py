from decimal import Decimal

import pytest

from orders_api import service


def test_get_product_unknown():
    with pytest.raises(service.UnknownProductError):
        service.get_product("p-999")


@pytest.mark.parametrize(
    ("quantity", "expected"),
    [(1, Decimal("0")), (9, Decimal("0")), (10, Decimal("0.05")), (50, Decimal("0.10"))],
)
def test_discount_rate_tiers(quantity, expected):
    assert service.discount_rate(quantity) == expected


def test_quote_in_base_currency():
    quote = service.quote_price("p-101", 2, "USD")
    assert quote.unit_price == Decimal("24.50")
    assert quote.total == Decimal("49.00")


def test_quote_with_discount_and_conversion():
    # 89.00 USD * 0.92 = 81.88 EUR; 10 units at 5% off = 777.86
    quote = service.quote_price("p-100", 10, "eur")
    assert quote.currency == "EUR"
    assert quote.unit_price == Decimal("81.88")
    assert quote.total == Decimal("777.86")


def test_quote_unknown_currency():
    with pytest.raises(service.UnknownCurrencyError):
        service.quote_price("p-100", 1, "XYZ")


def test_quote_invalid_quantity():
    with pytest.raises(service.InvalidQuantityError):
        service.quote_price("p-100", 0, "USD")


def test_place_order_takes_stock_and_is_kept():
    store = service.new_store()
    order = service.place_order(store, [("p-101", 3), ("p-102", 1)], "USD")
    assert order.total == Decimal("113.40")
    assert store.stock["p-101"] == 197
    assert service.get_order(store, order.id) == order


def test_place_order_out_of_stock_takes_nothing():
    store = service.new_store()
    with pytest.raises(service.OutOfStockError):
        service.place_order(store, [("p-101", 1), ("p-103", 26)], "USD")
    assert store.stock["p-101"] == 200
    assert store.orders == {}


def test_lines_of_the_same_product_add_up_against_stock():
    store = service.new_store()
    with pytest.raises(service.OutOfStockError):
        service.place_order(store, [("p-103", 20), ("p-103", 6)], "USD")


def test_get_order_unknown():
    with pytest.raises(service.UnknownOrderError):
        service.get_order(service.new_store(), "nope")
