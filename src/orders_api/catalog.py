"""The in-memory catalog: products, exchange rates and volume discounts.

Prices are in US dollars; other currencies are converted with fixed rates.
"""

from dataclasses import dataclass
from decimal import Decimal

BASE_CURRENCY = "USD"


@dataclass(frozen=True)
class Product:
    id: str
    name: str
    unit_price: Decimal  # in BASE_CURRENCY
    initial_stock: int


PRODUCTS: tuple[Product, ...] = (
    Product("p-100", "Trail backpack 30 L", Decimal("89.00"), 40),
    Product("p-101", "Insulated bottle 750 ml", Decimal("24.50"), 200),
    Product("p-102", "Headlamp 400 lm", Decimal("39.90"), 75),
    Product("p-103", "Rain jacket", Decimal("129.00"), 25),
    Product("p-104", "Trekking poles (pair)", Decimal("64.00"), 60),
)

# Units of the currency for one BASE_CURRENCY unit.
EXCHANGE_RATES: dict[str, Decimal] = {
    "USD": Decimal("1"),
    "EUR": Decimal("0.92"),
    "GBP": Decimal("0.79"),
    "CAD": Decimal("1.36"),
}

# (minimum quantity, discount rate), highest threshold first.
VOLUME_DISCOUNTS: tuple[tuple[int, Decimal], ...] = (
    (50, Decimal("0.10")),
    (10, Decimal("0.05")),
)
