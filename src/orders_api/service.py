"""Business logic: products, price quotes and orders, on an in-memory store.

Each gunicorn worker has its own store: stock and orders are not shared between workers and
are lost on restart.
"""

import logging
import threading
import uuid
from dataclasses import dataclass, field
from decimal import ROUND_HALF_UP, Decimal

from orders_api import catalog

logger = logging.getLogger(__name__)

CENT = Decimal("0.01")


class UnknownProductError(LookupError):
    """No product has this id."""


class UnknownOrderError(LookupError):
    """No order has this id."""


class UnknownCurrencyError(ValueError):
    """The currency has no exchange rate."""


class OutOfStockError(Exception):
    """Not enough stock for a line of an order."""


class InvalidQuantityError(ValueError):
    """A quantity is zero or negative."""


@dataclass(frozen=True)
class Quote:
    product_id: str
    quantity: int
    currency: str
    unit_price: Decimal
    discount_rate: Decimal
    total: Decimal


@dataclass(frozen=True)
class Order:
    id: str
    currency: str
    lines: tuple[Quote, ...]
    total: Decimal


@dataclass
class Store:
    """Stock per product and the orders placed, guarded by one lock."""

    stock: dict[str, int] = field(default_factory=dict)
    orders: dict[str, Order] = field(default_factory=dict)
    lock: threading.Lock = field(default_factory=threading.Lock)


def new_store() -> Store:
    """A store with every catalog product at its initial stock and no orders."""
    return Store(stock={p.id: p.initial_stock for p in catalog.PRODUCTS})


def list_products() -> tuple[catalog.Product, ...]:
    return catalog.PRODUCTS


def get_product(product_id: str) -> catalog.Product:
    for product in catalog.PRODUCTS:
        if product.id == product_id:
            return product
    raise UnknownProductError(product_id)


def exchange_rate(currency: str) -> Decimal:
    rate = catalog.EXCHANGE_RATES.get(currency.upper())
    if rate is None:
        raise UnknownCurrencyError(currency)
    return rate


def discount_rate(quantity: int) -> Decimal:
    """The volume discount for this quantity: the highest tier it reaches, else none."""
    for minimum, rate in catalog.VOLUME_DISCOUNTS:
        if quantity >= minimum:
            return rate
    return Decimal("0")


def quote_price(product_id: str, quantity: int, currency: str) -> Quote:
    """The price of `quantity` units of a product in `currency`, volume discount included."""
    if quantity < 1:
        raise InvalidQuantityError(quantity)
    product = get_product(product_id)
    rate = exchange_rate(currency)
    unit_price = (product.unit_price * rate).quantize(CENT, rounding=ROUND_HALF_UP)
    discount = discount_rate(quantity)
    total = (unit_price * quantity * (1 - discount)).quantize(CENT, rounding=ROUND_HALF_UP)
    return Quote(product.id, quantity, currency.upper(), unit_price, discount, total)


def place_order(store: Store, lines: list[tuple[str, int]], currency: str) -> Order:
    """Price every line, take the stock and record the order; all lines or none."""
    quotes = tuple(quote_price(product_id, quantity, currency) for product_id, quantity in lines)
    with store.lock:
        wanted: dict[str, int] = {}
        for quote in quotes:
            wanted[quote.product_id] = wanted.get(quote.product_id, 0) + quote.quantity
        for product_id, quantity in wanted.items():
            if store.stock.get(product_id, 0) < quantity:
                raise OutOfStockError(product_id)
        for product_id, quantity in wanted.items():
            store.stock[product_id] -= quantity
        total = sum((quote.total for quote in quotes), Decimal("0"))
        order = Order(str(uuid.uuid4()), currency.upper(), quotes, total)
        store.orders[order.id] = order
    logger.info(
        "Order placed",
        extra={"order_id": order.id, "lines": len(quotes), "currency": order.currency},
    )
    return order


def get_order(store: Store, order_id: str) -> Order:
    order = store.orders.get(order_id)
    if order is None:
        raise UnknownOrderError(order_id)
    return order
