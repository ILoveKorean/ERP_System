from typing import Optional

from fastapi import APIRouter, Depends
from supabase import Client

from app.config import get_supabase
from app.schemas import (
    AdjustStockRequest,
    ProduceRequest,
    ReceiveStockRequest,
    ShipStockRequest,
    TransactionOut,
)
from app.services.transactions import (
    adjust_stock,
    list_transactions,
    produce_item,
    receive_stock,
    ship_stock,
)

router = APIRouter(prefix="/transactions", tags=["transactions"])


@router.get("", response_model=list[TransactionOut])
def list_all(item_id: Optional[str] = None, supabase: Client = Depends(get_supabase)):
    return list_transactions(supabase, item_id)


@router.post("/receive", status_code=204)
def receive(req: ReceiveStockRequest, supabase: Client = Depends(get_supabase)):
    receive_stock(supabase, req)


@router.post("/ship", status_code=204)
def ship(req: ShipStockRequest, supabase: Client = Depends(get_supabase)):
    ship_stock(supabase, req)


@router.post("/produce", status_code=204)
def produce(req: ProduceRequest, supabase: Client = Depends(get_supabase)):
    produce_item(supabase, req)


@router.post("/adjust", status_code=204)
def adjust(req: AdjustStockRequest, supabase: Client = Depends(get_supabase)):
    adjust_stock(supabase, req)
