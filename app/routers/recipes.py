from fastapi import APIRouter, Depends
from supabase import Client

from app.config import get_supabase
from app.schemas import RecipeCreate, RecipeOut
from app.services.recipes import create_recipe, delete_recipe, list_recipe

router = APIRouter(prefix="/recipes", tags=["recipes"])


@router.post("", response_model=RecipeOut)
def create(recipe: RecipeCreate, supabase: Client = Depends(get_supabase)):
    return create_recipe(supabase, recipe)


@router.get("/{menu_item_id}", response_model=list[RecipeOut])
def list_for_menu(menu_item_id: str, supabase: Client = Depends(get_supabase)):
    return list_recipe(supabase, menu_item_id)


@router.delete("/{menu_item_id}/{ingredient_item_id}", status_code=204)
def delete(menu_item_id: str, ingredient_item_id: str, supabase: Client = Depends(get_supabase)):
    delete_recipe(supabase, menu_item_id, ingredient_item_id)
