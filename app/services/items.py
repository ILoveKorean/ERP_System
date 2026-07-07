from typing import Optional

from fastapi import HTTPException
from supabase import Client

from app.schemas import ItemCreate, ItemStockStatus, ItemUpdate

ITEMS_TABLE = "items"
STOCK_STATUS_VIEW = "v_item_stock_status"


def get_item(supabase: Client, item_id: str) -> dict:
    res = supabase.table(ITEMS_TABLE).select("*").eq("item_id", item_id).execute()
    if not res.data:
        raise HTTPException(status_code=404, detail=f"item not found: {item_id}")
    return res.data[0]


def list_items(supabase: Client, category: Optional[str] = None) -> list[dict]:
    query = supabase.table(ITEMS_TABLE).select("*")
    if category:
        query = query.eq("category", category)
    return query.execute().data


def create_item(supabase: Client, item: ItemCreate) -> dict:
    res = supabase.table(ITEMS_TABLE).insert(item.model_dump(mode="json")).execute()
    return res.data[0]


def update_item(supabase: Client, item_id: str, patch: ItemUpdate) -> dict:
    fields = patch.model_dump(exclude_unset=True)
    if not fields:
        return get_item(supabase, item_id)
    res = supabase.table(ITEMS_TABLE).update(fields).eq("item_id", item_id).execute()
    if not res.data:
        raise HTTPException(status_code=404, detail=f"item not found: {item_id}")
    return res.data[0]


def list_stock_status(supabase: Client) -> list[ItemStockStatus]:
    res = supabase.table(STOCK_STATUS_VIEW).select("*").execute()
    return [ItemStockStatus(**row) for row in res.data]
