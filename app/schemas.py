from datetime import date
from enum import Enum
from typing import Optional

from pydantic import BaseModel


class ItemCategory(str, Enum):
    raw_material = "원자재"
    semi_finished = "반제품"
    finished = "완제품"


class TransactionType(str, Enum):
    inbound = "입고"
    outbound = "출고"
    adjustment = "조정"


class ItemCreate(BaseModel):
    item_id: str
    item_name: str
    category: ItemCategory
    unit: str
    current_stock: float = 0
    required_stock: float = 0
    unit_cost: float = 0
    selling_price: float = 0


class ItemUpdate(BaseModel):
    item_name: Optional[str] = None
    unit: Optional[str] = None
    required_stock: Optional[float] = None
    selling_price: Optional[float] = None


class ItemOut(ItemCreate):
    pass


class RecipeCreate(BaseModel):
    menu_item_id: str
    ingredient_item_id: str
    qty_per_unit: float


class RecipeOut(RecipeCreate):
    pass


class ReceiveStockRequest(BaseModel):
    item_id: str
    qty: float
    unit_price: float
    note: Optional[str] = None


class ShipStockRequest(BaseModel):
    item_id: str
    qty: float
    note: Optional[str] = None


class ProduceRequest(BaseModel):
    item_id: str
    qty: float
    note: Optional[str] = None


class AdjustStockRequest(BaseModel):
    item_id: str
    qty: float
    note: Optional[str] = None


class TransactionOut(BaseModel):
    transaction_id: int
    item_id: str
    type: TransactionType
    qty: float
    unit_price: Optional[float] = None
    note: Optional[str] = None
    transaction_date: date


class StockStatus(str, Enum):
    ok = "흰색"
    warning = "주황"
    critical = "빨강"


class ItemStockStatus(BaseModel):
    item_id: str
    item_name: str
    current_stock: float
    required_stock: float
    status: StockStatus
