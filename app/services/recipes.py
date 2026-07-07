from fastapi import HTTPException
from supabase import Client

from app.schemas import RecipeCreate

RECIPES_TABLE = "recipe_master"


def list_recipe(supabase: Client, menu_item_id: str) -> list[dict]:
    res = (
        supabase.table(RECIPES_TABLE)
        .select("*")
        .eq("menu_item_id", menu_item_id)
        .execute()
    )
    return res.data


def create_recipe(supabase: Client, recipe: RecipeCreate) -> dict:
    res = supabase.table(RECIPES_TABLE).insert(recipe.model_dump()).execute()
    return res.data[0]


def delete_recipe(supabase: Client, menu_item_id: str, ingredient_item_id: str) -> None:
    res = (
        supabase.table(RECIPES_TABLE)
        .delete()
        .eq("menu_item_id", menu_item_id)
        .eq("ingredient_item_id", ingredient_item_id)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=404, detail="recipe not found")
