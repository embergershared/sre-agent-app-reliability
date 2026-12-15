"""The web API: routes, request and response shapes, and error mapping."""

from decimal import Decimal

from fastapi import FastAPI, Query, Request, status
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from orders_api import service
from orders_api.config import Settings, load_settings
from orders_api.logging_setup import configure_logging
from orders_api.telemetry import configure_telemetry, record_deployment

SERVICE_NAME = "orders-api"


class ProductOut(BaseModel):
    id: str
    name: str
    unit_price: Decimal
    currency: str


class QuoteOut(BaseModel):
    product_id: str
    quantity: int
    currency: str
    unit_price: Decimal
    discount_rate: Decimal
    total: Decimal


class OrderLineIn(BaseModel):
    product_id: str
    quantity: int = Field(ge=1)


class OrderIn(BaseModel):
    currency: str = "USD"
    lines: list[OrderLineIn] = Field(min_length=1)


class OrderOut(BaseModel):
    id: str
    currency: str
    lines: list[QuoteOut]
    total: Decimal


def _quote_out(quote: service.Quote) -> QuoteOut:
    return QuoteOut(
        product_id=quote.product_id,
        quantity=quote.quantity,
        currency=quote.currency,
        unit_price=quote.unit_price,
        discount_rate=quote.discount_rate,
        total=quote.total,
    )


def _order_out(order: service.Order) -> OrderOut:
    return OrderOut(
        id=order.id,
        currency=order.currency,
        lines=[_quote_out(line) for line in order.lines],
        total=order.total,
    )


def _error(status_code: int, detail: str) -> JSONResponse:
    return JSONResponse(status_code=status_code, content={"detail": detail})


def create_app(settings: Settings | None = None) -> FastAPI:
    """Build the app with its own store; tests pass their own settings."""
    settings = settings or load_settings()
    configure_logging(settings.log_level)
    app = FastAPI(title="Orders API", version=settings.commit_short)
    configure_telemetry(app, settings, SERVICE_NAME)
    store = service.new_store()

    @app.exception_handler(service.UnknownProductError)
    async def unknown_product(_: Request, error: service.UnknownProductError) -> JSONResponse:
        return _error(status.HTTP_404_NOT_FOUND, f"Unknown product: {error}")

    @app.exception_handler(service.UnknownOrderError)
    async def unknown_order(_: Request, error: service.UnknownOrderError) -> JSONResponse:
        return _error(status.HTTP_404_NOT_FOUND, f"Unknown order: {error}")

    @app.exception_handler(service.UnknownCurrencyError)
    async def unknown_currency(_: Request, error: service.UnknownCurrencyError) -> JSONResponse:
        return _error(status.HTTP_400_BAD_REQUEST, f"Unknown currency: {error}")

    @app.exception_handler(service.InvalidQuantityError)
    async def invalid_quantity(_: Request, error: service.InvalidQuantityError) -> JSONResponse:
        return _error(status.HTTP_400_BAD_REQUEST, f"Invalid quantity: {error}")

    @app.exception_handler(service.OutOfStockError)
    async def out_of_stock(_: Request, error: service.OutOfStockError) -> JSONResponse:
        return _error(status.HTTP_409_CONFLICT, f"Not enough stock for product: {error}")

    @app.get("/")
    def root() -> dict[str, str]:
        return {"service": SERVICE_NAME, "version": settings.commit_short}

    @app.get("/health")
    def health() -> dict[str, str]:
        return {"status": "ok"}

    @app.get("/version")
    def version() -> dict[str, str]:
        return {
            "commit": settings.commit_short,
            "pr_number": settings.pr_number,
            "pr_title": settings.pr_title,
        }

    @app.get("/products")
    def products() -> list[ProductOut]:
        return [
            ProductOut(
                id=p.id,
                name=p.name,
                unit_price=p.unit_price,
                currency=service.catalog.BASE_CURRENCY,
            )
            for p in service.list_products()
        ]

    @app.get("/products/{product_id}")
    def product(product_id: str) -> ProductOut:
        p = service.get_product(product_id)
        return ProductOut(
            id=p.id, name=p.name, unit_price=p.unit_price, currency=service.catalog.BASE_CURRENCY
        )

    @app.get("/prices/{product_id}")
    def price(
        product_id: str,
        quantity: int = Query(default=1, ge=1),
        currency: str = service.catalog.BASE_CURRENCY,
    ) -> QuoteOut:
        return _quote_out(service.quote_price(product_id, quantity, currency))

    @app.post("/orders", status_code=status.HTTP_201_CREATED)
    def create_order(body: OrderIn) -> OrderOut:
        lines = [(line.product_id, line.quantity) for line in body.lines]
        return _order_out(service.place_order(store, lines, body.currency))

    @app.get("/orders/{order_id}")
    def order(order_id: str) -> OrderOut:
        return _order_out(service.get_order(store, order_id))

    record_deployment(settings)
    return app
