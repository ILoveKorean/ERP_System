# ERP Inventory API — flexudio 연동 스펙

Base URL: 로컬 개발 시 `http://localhost:8000` (uvicorn 기본 포트). 배포 후에는 실제 호스트로 교체.
CORS는 전체 허용(`*`)이라 flexudio에서 어디서 호출하든 문제 없음.

모든 요청/응답 Content-Type은 `application/json`.

---

## 공통 에러 응답

재고 부족, 존재하지 않는 item_id 등 Postgres 함수에서 발생한 오류는 전부 **HTTP 400**으로 내려오고, 본문은:

```json
{ "detail": "재고 부족: item_id=RAW-001, 보유재고=3, 요청수량=10" }
```

flexudio 스크립트에서는 `status !== 200/204`일 때 `response.detail`을 그대로 사용자에게 보여주면 됨 (이미 한글 메시지). 별도 에러 메시지 매핑/번역 불필요.

FastAPI 자체 유효성 검사 실패(필드 누락 등)는 HTTP 422, 본문은 `{"detail": [...]}` (배열) 형태라 위와 다름 — 버튼 액션에서 필수 필드를 빈 값으로 안 보내도록 UI에서 막는 게 낫다.

---

## Items (`/items`)

| Method | Path | Body | 응답 |
|---|---|---|---|
| POST | `/items` | `ItemCreate` (아래) | `ItemOut` |
| GET | `/items?category=원자재` (category 생략 가능) | - | `ItemOut[]` |
| GET | `/items/status` | - | `ItemStockStatus[]` |
| GET | `/items/{item_id}` | - | `ItemOut` |
| PATCH | `/items/{item_id}` | `ItemUpdate` (아래) | `ItemOut` |

**ItemCreate**
```json
{
  "item_id": "RAW-001",
  "item_name": "밀가루",
  "category": "원자재",
  "unit": "kg",
  "current_stock": 0,
  "required_stock": 0,
  "unit_cost": 0,
  "selling_price": 0
}
```
`category`는 `"원자재" | "반제품" | "완제품"` 중 하나만 허용. `item_id` 접두사(`RAW-`/`SEMI-`/`MENU-`)가 category와 일치해야 DB 제약 통과.

**ItemUpdate** (전부 optional, 보낸 필드만 수정)
```json
{ "item_name": null, "unit": null, "required_stock": null, "selling_price": null }
```
`current_stock`, `unit_cost`, `category`, `item_id`는 여기로 못 고침 — 재고량/원가는 아래 transactions API를 통해서만 변경됨.

**ItemStockStatus** (`/items/status` 응답, 재고 현황판 화면용)
```json
{ "item_id": "RAW-001", "item_name": "밀가루", "current_stock": 3, "required_stock": 10, "status": "빨강" }
```
`status`: `"흰색"`(정상) / `"주황"`(경고) / `"빨강"`(부족).

---

## Recipes (`/recipes`)

| Method | Path | Body | 응답 |
|---|---|---|---|
| POST | `/recipes` | `RecipeCreate` | `RecipeOut` |
| GET | `/recipes/{menu_item_id}` | - | `RecipeOut[]` |
| DELETE | `/recipes/{menu_item_id}/{ingredient_item_id}` | - | 204 no body |

**RecipeCreate**
```json
{ "menu_item_id": "MENU-001", "ingredient_item_id": "SEMI-001", "qty_per_unit": 2 }
```

---

## Transactions (`/transactions`) — 버튼 액션은 대부분 여기

| Method | Path | Body | 응답 |
|---|---|---|---|
| GET | `/transactions?item_id=RAW-001` (item_id 생략 가능) | - | `TransactionOut[]` |
| POST | `/transactions/receive` | `ReceiveStockRequest` | 204 no body |
| POST | `/transactions/ship` | `ShipStockRequest` | 204 no body |
| POST | `/transactions/produce` | `ProduceRequest` | 204 no body |
| POST | `/transactions/adjust` | `AdjustStockRequest` | 204 no body |

**204 no body**란 성공해도 응답 본문이 비어있다는 뜻 — flexudio 스크립트에서 body 파싱하지 말고 status code만 확인. 실패 시엔 400 + `{"detail": "..."}`.

- **receive (입고)**
  ```json
  { "item_id": "RAW-001", "qty": 10, "unit_price": 1200, "note": "정기 입고" }
  ```
  `qty`는 반드시 양수. `unit_price`로 이동평균 `unit_cost` 재계산.

- **ship (출고)**
  ```json
  { "item_id": "MENU-001", "qty": 5, "note": "주문 #123" }
  ```
  버튼에 넘길 `qty`는 양수로 보내되, 내부적으로 DB는 음수로 기록(부호는 API가 알아서 처리하지 않음 — 스키마 확인 필요 시 `schema.sql` 참고). 재고 부족 시 반제품/완제품은 자동 생산 후 출고, 원자재는 그냥 "재고 부족" 오류.

- **produce (생산)**
  ```json
  { "item_id": "SEMI-001", "qty": 20, "note": "수동 생산" }
  ```
  레시피 없는 품목(원자재)에 호출하면 오류.

- **adjust (조정)**
  ```json
  { "item_id": "RAW-001", "qty": -2, "note": "실사 재고 조정" }
  ```
  `qty`는 양수/음수 다 가능(증감 직접 지정). 자동 생산 없음, `unit_cost` 안 건드림.

**TransactionOut** (조회 응답)
```json
{
  "transaction_id": 42,
  "item_id": "RAW-001",
  "type": "입고",
  "qty": 10,
  "unit_price": 1200,
  "note": "정기 입고",
  "transaction_date": "2026-07-07"
}
```

---

## 헬스체크

`GET /health` → `{"status": "ok"}` — flexudio 쪽에서 API 연결 테스트용으로 먼저 호출해보기 좋음.
