from typing import Optional

from fastapi import HTTPException
from postgrest.exceptions import APIError
from supabase import Client

from app.schemas import (
    AdjustStockRequest,
    ProduceRequest,
    ReceiveStockRequest,
    ShipStockRequest,
)

TRANSACTIONS_TABLE = "stock_transactions"


def _call_rpc(supabase: Client, fn_name: str, params: dict) -> None:
    try:
        supabase.rpc(fn_name, params).execute()
    except APIError as e:
        raise HTTPException(status_code=400, detail=e.message) from e


def list_transactions(supabase: Client, item_id: Optional[str] = None) -> list[dict]:
    query = supabase.table(TRANSACTIONS_TABLE).select("*").order("transaction_id", desc=True)
    if item_id:
        query = query.eq("item_id", item_id)
    return query.execute().data


def receive_stock(supabase: Client, req: ReceiveStockRequest) -> None:
    _call_rpc(
        supabase,
        "receive_stock",
        {
            "p_item_id": req.item_id,
            "p_qty": req.qty,
            "p_unit_price": req.unit_price,
            "p_note": req.note,
        },
    )


def ship_stock(supabase: Client, req: ShipStockRequest) -> None:
    _call_rpc(
        supabase,
        "ship_stock",
        {
            "p_item_id": req.item_id,
            "p_qty": req.qty,
            "p_note": req.note,
        },
    )


def produce_item(supabase: Client, req: ProduceRequest) -> None:
    _call_rpc(
        supabase,
        "produce_item",
        {
            "p_item_id": req.item_id,
            "p_qty": req.qty,
            "p_note": req.note,
        },
    )


def adjust_stock(supabase: Client, req: AdjustStockRequest) -> None:
    _call_rpc(
        supabase,
        "adjust_stock",
        {
            "p_item_id": req.item_id,
            "p_qty": req.qty,
            "p_note": req.note,
        },
    )
