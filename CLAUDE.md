# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A small-business (소상공인) inventory ERP, Phase 1 of a two-phase plan (see `erp_inventory_schema.md` for the Phase 2 knowledge-graph/LLM-self-tuning rationale — not implemented yet). Backend is a thin FastAPI proxy in front of Supabase (Postgres). The frontend is built in **flexudio**, a low-code tool where scripts wired to UI buttons call this API directly over HTTP — there is no other consumer of this API to design around.

## Commands

```
pip install -r requirements.txt
python -m uvicorn main:app --reload
```

Requires a `.env` in the repo root with `SUPABASE_URL` and `SUPABASE_KEY` (`app/config.py:12-13`) — `get_supabase()` reads these via `os.environ[...]` (no default), so the server fails at request time with a `KeyError` if either is missing.

`uvicorn` is not on PATH in this environment — always invoke it via `python -m uvicorn`, not bare `uvicorn`. There is no lint or test suite configured in this repo yet.

## Source of truth: schema.sql, not the Python

`schema.sql` is the authoritative, up-to-date DB definition. `erp_inventory_schema.md` documents the same design but can lag behind it — when they disagree, trust `schema.sql`.

**Editing `schema.sql` does not touch the live database.** It is a local reference file; changes only take effect once manually pasted into the Supabase SQL Editor. When you change a function or view, give the user the `create or replace function/view ...` block to run themselves — never the `create table`/`create type` statements, since the tables already hold data and rerunning those will error.

All business logic that mutates stock lives in Postgres, not Python:
- `receive_stock` (입고) — moving-average `unit_cost` recalculation. Pure inflow: there's no "required quantity" to fall short of, so the `ship_stock` auto-production pattern below doesn't apply — don't add it here.
- `ship_stock` (출고) — snapshots `unit_cost` as the transaction's `unit_price` for COGS; if current stock is short and the item has a recipe (SEMI/MENU), auto-produces the shortfall via `produce_item` before shipping — raw materials (no recipe) still hard-fail with "재고 부족"
- `produce_item` (생산) — walks `recipe_master`, recursively produces short semi-finished ingredients (depth-capped at 10 to catch circular recipes), raises if the target item has no recipe at all (raw materials must use `receive_stock` instead)
- `adjust_stock` (조정) — free-sign correction, blocks going negative. Deliberately does **not** get `ship_stock`'s auto-produce-on-shortfall behavior: it represents a ground-truth physical-count correction, not order fulfillment, so auto-producing to avoid a negative result would fabricate transactions to mask a real discrepancy. It also explicitly never touches `unit_cost`, which calling `produce_item` (moving-average recalculation) would violate.
- `v_item_stock_status` — view computing 흰색/주황/빨강 from `current_stock` vs `required_stock`
- `get_daily_demand` (read-only, `language sql stable`) — zero-fills non-sale days over a date range from `stock_transactions` (출고 rows only); this is the shared input every 예상판매량 (demand forecast) formula is meant to build on top of, not itself a forecast

**Never update `items.current_stock` directly from application code** — always go through one of the four RPC functions above, even for new features. This keeps row locking (`for update`) and cost recalculation correct.

## Backend layering

`main.py` → `app/routers/*` → `app/services/*` → Supabase client (`app/config.py:get_supabase`). Routers are thin FastAPI wiring; services are thin wrappers that either query tables directly (items/recipes CRUD) or call `supabase.rpc(fn_name, params)` for the four stock-mutation functions above.

`app/services/transactions.py` has a `_call_rpc` helper that catches `postgrest.exceptions.APIError` and re-raises as `HTTPException(400, detail=e.message)`. The Postgres `raise exception` text (in Korean) flows through unchanged into the JSON `detail` field — flexudio reads this directly to show the user the reason a button action failed (e.g. "재고 부족: item_id=..., 보유재고=..., 요청수량=..."). When adding new RPC-backed endpoints, keep using this pattern rather than duplicating validation in Python — the Postgres function is the one place the error message and the row lock live together.

## Schema conventions

- `item_id` is a natural key with an enforced prefix/category correspondence: `RAW-*`=원자재, `SEMI-*`=반제품, `MENU-*`=완제품 (`items_prefix_category_match` constraint).
- `stock_transactions.type` (입고/출고/조정) has a DB-level sign constraint: 입고 qty must be >0, 출고 must be <0, 조정 can be either.
- Single-tenant (one store) — there is no company/tenant column or scoping anywhere in the schema.

## CORS

`main.py` allows all origins/methods/headers — required because flexudio calls this API cross-origin from wherever it runs. Don't tighten this without checking how flexudio is actually deployed.
