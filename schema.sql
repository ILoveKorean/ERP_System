-- 소상공인 ERP - 재고관리 DB 스키마 (Phase 1)
-- Supabase(PostgreSQL) SQL Editor에 그대로 실행

-- ============================================================
-- 1. ENUM 타입
-- ============================================================

create type item_category as enum ('원자재', '반제품', '완제품');
create type txn_type as enum ('입고', '출고', '조정');

-- ============================================================
-- 2. items (품목마스터)
-- ============================================================

create table items (
  item_id         text primary key,
  item_name       text not null,
  category        item_category not null,
  unit            text not null,
  current_stock   numeric not null default 0,
  required_stock  numeric not null default 0,
  unit_cost       numeric not null default 0,
  selling_price   numeric not null default 0,

  constraint items_item_id_format
    check (item_id ~ '^(RAW|SEMI|MENU)-[0-9]+$'),

  -- item_id prefix와 category 일치 강제 (RAW=원자재, SEMI=반제품, MENU=완제품)
  constraint items_prefix_category_match
    check (
      (item_id like 'RAW-%'  and category = '원자재') or
      (item_id like 'SEMI-%' and category = '반제품') or
      (item_id like 'MENU-%' and category = '완제품')
    )
);

-- ============================================================
-- 3. recipe_master (레시피 마스터: 완제품/반제품 1단위당 원재료 소모량)
-- ============================================================

create table recipe_master (
  menu_item_id       text not null references items(item_id),
  ingredient_item_id text not null references items(item_id),
  qty_per_unit       numeric not null check (qty_per_unit > 0),

  primary key (menu_item_id, ingredient_item_id),
  constraint recipe_master_no_self_reference
    check (menu_item_id <> ingredient_item_id)
);

create index idx_recipe_master_ingredient on recipe_master(ingredient_item_id);

-- ============================================================
-- 4. stock_transactions (입출고 이력)
-- ============================================================

create table stock_transactions (
  transaction_id   bigint generated always as identity primary key,
  item_id          text not null references items(item_id),
  type             txn_type not null,
  qty              numeric not null,  -- 입고: 양수, 출고: 음수, 조정: 양/음 모두 가능
  transaction_date date not null default current_date,
  day_of_week      smallint generated always as (extract(dow from transaction_date)) stored, -- 0=일 ... 6=토
  unit_price       numeric,  -- 입고는 실제 매입단가, 출고는 출고 시점 unit_cost 스냅샷(COGS용) - 계산/기입은 백엔드 책임
  note             text,

  constraint stock_transactions_qty_sign
    check (
      (type = '입고' and qty > 0) or
      (type = '출고' and qty < 0) or
      (type = '조정')
    )
);

create index idx_stock_transactions_item_date on stock_transactions(item_id, transaction_date);

-- ============================================================
-- 트리거 없음. 대신 명시적으로 호출하는 함수 2개만 제공한다.
-- (고정된 산수/규칙만 DB 함수로 처리하고, 매장별로 달라질 수 있는 로직-예상판매량
--  튜닝 등-은 여기 넣지 않고 계속 백엔드가 처리한다.)
-- ============================================================

-- receive_stock: 원재료 등 매입/입고 처리 (이동평균법으로 unit_cost 갱신)
create or replace function receive_stock(
  p_item_id    text,
  p_qty        numeric,
  p_unit_price numeric,
  p_note       text default null
)
returns void
language plpgsql
as $$
declare
  v_old_stock numeric;
  v_old_cost  numeric;
  v_new_cost  numeric;
begin
  if p_qty <= 0 then
    raise exception '입고 수량은 0보다 커야 합니다.';
  end if;

  select current_stock, unit_cost into v_old_stock, v_old_cost
  from items where item_id = p_item_id
  for update;

  if not found then
    raise exception '존재하지 않는 item_id: %', p_item_id;
  end if;

  v_new_cost := (v_old_stock * v_old_cost + p_qty * p_unit_price) / (v_old_stock + p_qty);

  insert into stock_transactions (item_id, type, qty, unit_price, note)
  values (p_item_id, '입고', p_qty, p_unit_price, p_note);

  update items
  set current_stock = v_old_stock + p_qty,
      unit_cost = v_new_cost
  where item_id = p_item_id;
end;
$$;

-- ship_stock: 판매/폐기 등 일반 출고 처리 (COGS용으로 출고 시점 unit_cost 스냅샷)
-- 재고 부족 시, 레시피가 있는 품목(반제품/완제품)이면 produce_item으로 부족분을 자동 생산 후 출고.
-- 레시피가 없는 품목(원자재)은 자동 생산이 불가능하므로 기존처럼 재고부족 에러.
create or replace function ship_stock(
  p_item_id text,
  p_qty     numeric,  -- 출고할 수량(양수로 입력)
  p_note    text default null
)
returns void
language plpgsql
as $$
declare
  v_old_stock  numeric;
  v_cost       numeric;
  v_shortfall  numeric;
  v_has_recipe boolean;
begin
  if p_qty <= 0 then
    raise exception '출고 수량은 0보다 커야 합니다.';
  end if;

  select current_stock into v_old_stock
  from items where item_id = p_item_id
  for update;

  if not found then
    raise exception '존재하지 않는 item_id: %', p_item_id;
  end if;

  if v_old_stock < p_qty then
    select exists(
      select 1 from recipe_master where menu_item_id = p_item_id
    ) into v_has_recipe;

    if not v_has_recipe then
      raise exception '재고 부족: item_id=%, 보유재고=%, 요청수량=%', p_item_id, v_old_stock, p_qty;
    end if;

    v_shortfall := p_qty - v_old_stock;
    perform produce_item(p_item_id, v_shortfall, p_note);
  end if;

  select current_stock, unit_cost into v_old_stock, v_cost
  from items where item_id = p_item_id
  for update;

  insert into stock_transactions (item_id, type, qty, unit_price, note)
  values (p_item_id, '출고', -1 * p_qty, v_cost, p_note);

  update items
  set current_stock = v_old_stock - p_qty
  where item_id = p_item_id;
end;
$$;

-- adjust_stock: 재고 조정(실사 오차 등, +/- 모두 가능. unit_cost는 변경하지 않음)
create or replace function adjust_stock(
  p_item_id text,
  p_qty     numeric,  -- 조정량(+면 증가, -면 감소)
  p_note    text default null
)
returns void
language plpgsql
as $$
declare
  v_old_stock numeric;
begin
  if p_qty = 0 then
    raise exception '조정 수량은 0이 될 수 없습니다.';
  end if;

  select current_stock into v_old_stock
  from items where item_id = p_item_id
  for update;

  if not found then
    raise exception '존재하지 않는 item_id: %', p_item_id;
  end if;

  if v_old_stock + p_qty < 0 then
    raise exception '조정 후 재고가 음수가 됩니다: item_id=%, 보유재고=%, 조정량=%', p_item_id, v_old_stock, p_qty;
  end if;

  insert into stock_transactions (item_id, type, qty, unit_price, note)
  values (p_item_id, '조정', p_qty, null, p_note);

  update items
  set current_stock = v_old_stock + p_qty
  where item_id = p_item_id;
end;
$$;

-- produce_item: 완제품/반제품 생산 (레시피 기준 재료 확인 -> 반제품 부족분은 재귀 생산 -> 차감 -> 생산원가로 unit_cost 갱신)
create or replace function produce_item(
  p_item_id text,
  p_qty     numeric,
  p_note    text default null,
  p_depth   int default 0
)
returns void
language plpgsql
as $$
declare
  v_ingredient        record;
  v_required          numeric;
  v_available         numeric;
  v_shortfall         numeric;
  v_has_recipe        boolean;
  v_ingredient_cost   numeric;
  v_production_cost   numeric := 0;
  v_old_stock         numeric;
  v_old_cost          numeric;
  v_new_cost          numeric;
begin
  if p_qty <= 0 then
    raise exception '생산 수량은 0보다 커야 합니다.';
  end if;

  if p_depth > 10 then
    raise exception '레시피 재귀 깊이 초과(순환 참조 의심): item_id=%', p_item_id;
  end if;

  if not exists (select 1 from recipe_master where menu_item_id = p_item_id) then
    raise exception '레시피가 없는 품목은 생산할 수 없습니다(원자재는 receive_stock 사용): item_id=%', p_item_id;
  end if;

  -- 1. 재료 확인. 부족하고 그 재료 자체가 레시피(반제품)를 갖고 있으면 부족분만큼 먼저 재귀 생산.
  --    레시피가 없는 원자재인데 부족하면 자동생산 불가 -> 진짜 재고부족 에러.
  for v_ingredient in
    select ingredient_item_id, qty_per_unit
    from recipe_master
    where menu_item_id = p_item_id
  loop
    v_required := v_ingredient.qty_per_unit * p_qty;

    select current_stock into v_available
    from items where item_id = v_ingredient.ingredient_item_id
    for update;

    if v_available < v_required then
      v_shortfall := v_required - v_available;

      select exists(
        select 1 from recipe_master where menu_item_id = v_ingredient.ingredient_item_id
      ) into v_has_recipe;

      if v_has_recipe then
        perform produce_item(v_ingredient.ingredient_item_id, v_shortfall, p_note, p_depth + 1);
      else
        raise exception '재고 부족(원자재는 자동생산 불가): item_id=%, 필요수량=%, 보유재고=%',
          v_ingredient.ingredient_item_id, v_required, v_available;
      end if;
    end if;
  end loop;

  -- 2. 원재료(또는 반제품) 차감 + 이번 생산의 원가 누적
  for v_ingredient in
    select ingredient_item_id, qty_per_unit
    from recipe_master
    where menu_item_id = p_item_id
  loop
    v_required := v_ingredient.qty_per_unit * p_qty;

    select current_stock, unit_cost into v_available, v_ingredient_cost
    from items where item_id = v_ingredient.ingredient_item_id;

    v_production_cost := v_production_cost + (v_required * v_ingredient_cost);

    insert into stock_transactions (item_id, type, qty, unit_price, note)
    values (
      v_ingredient.ingredient_item_id,
      '출고',
      -1 * v_required,
      v_ingredient_cost,
      coalesce(p_note, 'produce_item(' || p_item_id || ') 소모')
    );

    update items
    set current_stock = v_available - v_required
    where item_id = v_ingredient.ingredient_item_id;
  end loop;

  -- 3. 생산된 완제품/반제품 자체를 이동평균법으로 입고 처리
  select current_stock, unit_cost into v_old_stock, v_old_cost
  from items where item_id = p_item_id
  for update;

  if not found then
    raise exception '존재하지 않는 item_id: %', p_item_id;
  end if;

  v_new_cost := (v_old_stock * v_old_cost + v_production_cost) / (v_old_stock + p_qty);

  insert into stock_transactions (item_id, type, qty, unit_price, note)
  values (p_item_id, '입고', p_qty, v_production_cost / p_qty, coalesce(p_note, '생산'));

  update items
  set current_stock = v_old_stock + p_qty,
      unit_cost = v_new_cost
  where item_id = p_item_id;
end;
$$;

-- ============================================================
-- 5. v_item_stock_status (재고 상태 뷰: 흰색/주황/빨강)
-- ============================================================

create or replace view v_item_stock_status as
select
  item_id,
  item_name,
  current_stock,
  required_stock,
  case
    when current_stock <= 0             then '빨강'
    when current_stock < required_stock then '주황'
    else '흰색'
  end as status
from items;

-- ============================================================
-- 6. get_daily_demand: 빈 날짜(무판매일)를 0으로 채운 일별 출고(수요) 시계열
--    예상판매량 계산식(후보 1/2/3 등)은 전부 이 함수 결과를 공용으로 가져다 씀
-- ============================================================

create or replace function get_daily_demand(
  p_item_id    text,
  p_start_date date,
  p_end_date   date default current_date
)
returns table (sales_date date, qty numeric, day_of_week smallint)
language sql
stable
as $$
  select
    d.sales_date,
    coalesce(sum(-1 * t.qty), 0) as qty,
    extract(dow from d.sales_date)::smallint as day_of_week
  from generate_series(p_start_date, p_end_date, interval '1 day') as d(sales_date)
  left join stock_transactions t
    on t.item_id = p_item_id
    and t.type = '출고'
    and t.transaction_date = d.sales_date
  group by d.sales_date
  order by d.sales_date;
$$;
