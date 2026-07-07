# flextudio ↔ ERP Inventory API 연결 가이드

flextudio의 "API 연동" 화면(Method/URL, Header, Params, Body, Result Convert Script, 에러 처리)에
이 프로젝트의 엔드포인트를 어떻게 채워 넣을지 정리한 문서. 엔드포인트별 요청/응답 스펙 자체는
`flexudio_api_spec.md` 참고 — 이 문서는 "그 스펙을 flextudio 화면 어디에 넣는지"에 집중.

---

## 0. 공통 설정

- **Base URL**: 로컬 개발 중엔 `http://localhost:8000`, 배포 후엔 실제 서버 주소로 교체.
  → flextudio가 로컬(`localhost`)을 호출할 수 있는 환경인지 먼저 확인 필요 (flextudio 서버가
  클라우드에서 도는 SaaS라면 로컬 uvicorn에 못 닿음 — 이 경우 배포부터 선행해야 함).
- **Header**: `Content-Type: application/json` 한 줄만 있으면 됨. 인증 토큰 없음(단일 매장,
  별도 auth 레이어 없음) — Secret Key(`{=Token}`) 설정 불필요.
- **Result Convert Script**: 대부분의 GET 응답은 이미 배열/객체 JSON이라 변환 스크립트 없이 그대로
  사용 가능. `POST /transactions/*` 계열은 성공 시 204(본문 없음) — Result Convert Script에서
  본문이 비어 있어도 에러 처리 로직이 죽지 않게 널 체크 필요.

---

## 1. 에러 처리 매핑 (가장 중요)

flextudio는 응답의 특정 필드를 `{=Result.errMsg}` 형태로 지정하면 그 값을 팝업으로 띄워준다.
이 API는 에러 시 필드명이 `errMsg`가 아니라 **`detail`**이다:

```json
{ "detail": "재고 부족: item_id=RAW-001, 보유재고=3, 요청수량=10" }
```

→ 각 API 템플릿의 에러 감지 설정에서 `{=Result.errMsg}` 대신 **`{=Result.detail}`**을 참조하도록
설정. HTTP 상태코드는 400(비즈니스 룰 위반) 또는 422(FastAPI 자체 필드 검증 실패, `detail`이
문자열이 아니라 배열이라 형태가 다름 — 필수 필드 누락 없게 UI에서 먼저 막는 걸 권장).

성공 응답(200/204)엔 `detail` 필드가 없으므로, "detail 필드 존재 여부"로 성공/실패를 가르는 게
가장 단순한 분기 조건.

---

## 2. 엔드포인트별 템플릿 설정값

### GET /items — 품목 목록
- Method/URL: `GET`, `{=BaseURL}/items` (category 필터 시 `?category={=Event.category}`)
- Header: `Content-Type: application/json`
- Params/Body: 없음
- 용도: 품목 관리 화면 리스트 바인딩

### GET /items/status — 재고 현황판 (흰색/주황/빨강)
- Method/URL: `GET`, `{=BaseURL}/items/status`
- 용도: 대시보드/재고 현황 화면. `status` 필드값(`흰색`/`주황`/`빨강`)으로 행 색상 조건부 서식

### POST /items — 품목 등록
- Method/URL: `POST`, `{=BaseURL}/items`
- Body(ParamBlocks 예):
  ```json
  {
    "item_id": "{=ParamBlocks[0][0]}",
    "item_name": "{=ParamBlocks[0][1]}",
    "category": "{=ParamBlocks[0][2]}",
    "unit": "{=ParamBlocks[0][3]}",
    "current_stock": 0,
    "required_stock": 0,
    "unit_cost": 0,
    "selling_price": 0
  }
  ```
- 주의: `item_id` 접두사(`RAW-`/`SEMI-`/`MENU-`)와 `category`가 안 맞으면 400 (`detail`에 제약
  위반 메시지). 등록 폼에서 category 선택값에 따라 item_id 접두사를 자동으로 붙여주는 편이 안전.

### PATCH /items/{item_id} — 품목 수정
- Method/URL: `PATCH`, `{=BaseURL}/items/{=Event.item_id}`
- Body: 바꿀 필드만 (`item_name`, `unit`, `required_stock`, `selling_price` 중 일부)

### GET /recipes/{menu_item_id} / POST /recipes / DELETE /recipes/{menu}/{ingredient}
- 완제품/반제품 상세 화면의 "레시피" 탭에서 사용. Method/URL에 `{=Event.menu_item_id}`,
  `{=Event.ingredient_item_id}` 이벤트 키 바인딩.

### POST /transactions/receive — 입고 버튼
- Method/URL: `POST`, `{=BaseURL}/transactions/receive`
- Body:
  ```json
  { "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "unit_price": {=Event.unit_price}, "note": "{=Event.note}" }
  ```
- 성공: 204 (본문 없음) → 화면 새로고침/토스트만. 실패: `{=Result.detail}` 팝업.

### POST /transactions/ship — 출고 버튼
- Body:
  ```json
  { "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "note": "{=Event.note}" }
  ```
- ⚠️ `qty` 부호: 지난 대화에서 확인 보류된 부분 — DB는 출고 트랜잭션에 음수 qty를 요구하는데
  API가 양수를 받아 내부에서 뒤집는지 미확인. **버튼에 양수를 그대로 넣기 전에 실제 호출로
  1회 테스트해서 성공하는지 확인 필요** (flextudio Test 패널로 바로 검증 가능).

### POST /transactions/produce — 생산 버튼
- Body: `{ "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "note": "{=Event.note}" }`
- 레시피 없는 원자재 item_id로 호출하면 400.

### POST /transactions/adjust — 재고 조정 버튼
- Body: `{ "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "note": "{=Event.note}" }`
- `qty`는 음수도 허용(증감 직접 입력) — 조정 폼에 +/- 토글이나 부호 입력 필요.

### GET /transactions — 거래 내역 조회
- Method/URL: `GET`, `{=BaseURL}/transactions` (item_id 필터 시 `?item_id={=Event.item_id}`)

### GET /health — 연결 테스트용
- 다른 작업 전에 flextudio Test 패널에서 이거 먼저 호출해서 `{"status":"ok"}` 나오는지 확인
  → Base URL/CORS/네트워크 문제를 다른 엔드포인트와 분리해서 먼저 잡을 수 있음.

---

## 3. 권장 진행 순서

1. `GET /health`로 flextudio → API 연결 자체가 되는지 확인 (로컬 uvicorn이면 flextudio가 그
   주소에 닿을 수 있는 환경인지부터 검증).
2. `GET /items/status` 같은 단순 조회 1개로 Result Convert Script 없이 데이터 바인딩이 화면에
   잘 뜨는지 확인.
3. 에러 매핑(`{=Result.detail}`)을 트랜잭션 API 중 하나(`/transactions/adjust`가 가장 단순)로
   먼저 검증 — 일부러 잘못된 item_id를 넣어 400 팝업이 뜨는지 테스트.
4. 나머지 버튼 액션(입고/출고/생산) 순서로 확장. 출고는 위 qty 부호 이슈 먼저 확인.
