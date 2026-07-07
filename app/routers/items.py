from typing import Optional

from fastapi import APIRouter, Depends
from supabase import Client

from app.config import get_supabase
from app.schemas import ItemCreate, ItemOut, ItemStockStatus, ItemUpdate
from app.services.items import create_item, get_item, list_items, list_stock_status, update_item

router = APIRouter(prefix="/items", tags=["items"])


@router.post("", response_model=ItemOut)
def create(item: ItemCreate, supabase: Client = Depends(get_supabase)):
    return create_item(supabase, item)


@router.get("", response_model=list[ItemOut])
def list_all(category: Optional[str] = None, supabase: Client = Depends(get_supabase)):
    return list_items(supabase, category)


@router.get("/status", response_model=list[ItemStockStatus])
def status(supabase: Client = Depends(get_supabase)):
    return list_stock_status(supabase)


@router.get("/{item_id}", response_model=ItemOut)
def read(item_id: str, supabase: Client = Depends(get_supabase)):
    return get_item(supabase, item_id)


@router.patch("/{item_id}", response_model=ItemOut)
def update(item_id: str, patch: ItemUpdate, supabase: Client = Depends(get_supabase)):
    return update_item(supabase, item_id, patch)
