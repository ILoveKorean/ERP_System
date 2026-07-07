# ERP API × flextudio 연결 — 처음부터 끝까지

처음 이 작업을 하는 사람을 위한 순서대로 따라가는 가이드. 각 단계는 이전 단계가 끝나야
의미가 있으니 순서를 건너뛰지 말 것. 세부 스펙은 `flexudio_api_spec.md`(엔드포인트별 요청/응답),
`flexudio_connection_guide.md`(flextudio 필드 매핑)에 더 자세히 있고 이 문서는 그 둘을 "어떤
순서로" 쓰는지 안내.

---

## 0단계. 지금 상태 파악

- 백엔드(FastAPI, `main.py`)는 완성돼 있고 items/recipes/transactions 세 영역 API 제공.
- `.env`에 Supabase 연결 정보(`SUPABASE_URL`, `SUPABASE_KEY`)는 이미 들어있음.
- **지금은 로컬(`uvicorn --reload`)로만 실행 가능한 상태 — 아직 어디에도 배포되어 있지 않음.**
  이게 1단계 다음에 바로 막힐 수 있는 지점이니 미리 인지하고 시작.

---

## 1단계. API가 로컬에서 정상 동작하는지 먼저 확인

```
pip install -r requirements.txt
python -m uvicorn main:app --reload
```

브라우저에서 `http://localhost:8000/health` 접속 → `{"status":"ok"}`가 나오면 정상.
`http://localhost:8000/docs`에 가면 Swagger UI로 전체 엔드포인트를 한눈에 볼 수 있어서, flextudio
설정 중 헷갈리면 이 페이지에서 실제 요청/응답을 직접 눌러서 확인 가능.

여기서 안 되면(예: `KeyError`) `.env`의 `SUPABASE_URL`/`SUPABASE_KEY`부터 확인.

---

## 2단계. flextudio가 이 API에 실제로 닿을 수 있는지 확인 — 배포 여부 결정

flextudio는 클라우드 서비스이므로 **내 컴퓨터의 `localhost:8000`을 호출할 수 없음.** 즉 flextudio
연동을 시작하려면 먼저 이 API를 외부에서 접근 가능한 주소로 올려야 함.

- 이 프로젝트엔 아직 배포 설정(Dockerfile, Procfile 등)이 없음 — Render/Railway/Fly.io 중
  하나를 골라 배포부터 진행해야 함 (아직 안 했다면 이 단계에서 먼저 결정 필요).
- 배포 후 나온 공개 URL(예: `https://erp-api-xxxx.onrender.com`)이 이후 모든 단계의
  **Base URL**이 됨.
- CORS는 `main.py`에서 이미 전체 허용(`*`)이라 배포 후에도 별도 설정 불필요.

---

## 3단계. flextudio에 API 템플릿 기본값 등록

flextudio API 연동 화면에서:

- **Base URL**: 2단계에서 얻은 배포 주소
- **Header**: `Content-Type: application/json` (인증 토큰 없음 — 이 API엔 auth 레이어가 없음)

---

## 4단계. 첫 연결 테스트 — `/health`

- Method/URL: `GET`, `{=BaseURL}/health`
- Test 패널에서 실행 → `{"status":"ok"}` 확인.
- **여기서 실패하면 이후 어떤 엔드포인트도 안 됨** — Base URL 오타, 배포 서버 다운, 방화벽 등을
  먼저 의심. 다른 엔드포인트 설정으로 넘어가기 전에 반드시 이 단계부터 통과시킬 것.

---

## 5단계. 에러 응답 규칙 미리 파악 (모든 엔드포인트 공통)

- 실패 시 항상 HTTP 400 + `{"detail": "한글 에러 메시지"}` 형태로 옴
  (예: `"재고 부족: item_id=RAW-001, 보유재고=3, 요청수량=10"`).
- flextudio 기본 에러 필드는 `{=Result.errMsg}`인데, 이 API는 **`detail`**을 쓰므로 각 템플릿의
  에러 감지 설정을 **`{=Result.detail}`**로 바꿔야 팝업이 뜸.
- 성공 응답(200/204)엔 `detail` 필드가 없음 — "detail 있음/없음"으로 성공·실패 분기 가능.
- FastAPI 자체 검증 실패(필수 필드 누락)는 422이고 `detail`이 배열 형태라 다르게 생김 — UI에서
  필수 입력값 비움 방지로 아예 안 만나는 게 편함.

---

## 6단계. 가장 단순한 조회 API로 데이터 바인딩 연습 — `GET /items/status`

- Method/URL: `GET`, `{=BaseURL}/items/status`
- 응답 배열을 화면 리스트/테이블에 바인딩해보고, `status` 필드(`흰색`/`주황`/`빨강`)로 조건부
  서식(행 색상)까지 적용해보면 이후 다른 조회 API는 패턴이 같아서 빠르게 반복 가능.

---

## 7단계. 나머지 조회 API 연결

같은 패턴 반복:

- `GET /items` (품목 목록, `?category=` 필터 선택)
- `GET /items/{item_id}` (품목 상세)
- `GET /recipes/{menu_item_id}` (레시피 조회)
- `GET /transactions` (거래 내역, `?item_id=` 필터 선택)

---

## 8단계. 쓰기(버튼 액션) API 연결 — 에러 매핑을 실제로 검증

**`POST /transactions/adjust`(재고 조정)부터 시작** — 로직이 제일 단순(자동 생산 없음, 부호
자유)해서 에러 처리가 제대로 작동하는지 검증하기 좋음.

1. 정상적인 item_id로 호출 → 204(본문 없음) 확인, 화면에서 재고 반영 확인.
2. 일부러 존재하지 않는 item_id로 호출 → 400 + `{"detail":"존재하지 않는 item_id: ..."}` →
   5단계에서 설정한 `{=Result.detail}` 매핑이 팝업으로 뜨는지 확인.

이 두 가지가 다 되면 에러 처리 패턴은 이후 모든 버튼에 그대로 재사용 가능.

Body:
```json
{ "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "note": "{=Event.note}" }
```
(`qty`는 +/- 둘 다 허용 — 조정 폼에 부호 입력 또는 증가/감소 토글 필요)

---

## 9단계. 나머지 트랜잭션 버튼 — 입고 → 생산 → 출고 순서로

세 개 다 **`qty`는 항상 양수**로 보냄 (DB 함수 내부에서 부호 처리를 알아서 함 — 확인 완료).

- **`POST /transactions/receive`** (입고)
  ```json
  { "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "unit_price": {=Event.unit_price}, "note": "{=Event.note}" }
  ```
  `unit_price`로 이동평균 `unit_cost`가 재계산됨.

- **`POST /transactions/produce`** (생산)
  ```json
  { "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "note": "{=Event.note}" }
  ```
  레시피 없는 품목(원자재)에 호출하면 400 — 원자재 버튼에는 이 액션을 아예 안 붙이는 게 안전.

- **`POST /transactions/ship`** (출고)
  ```json
  { "item_id": "{=Event.item_id}", "qty": {=Event.qty}, "note": "{=Event.note}" }
  ```
  재고 부족 + 레시피 있는 품목이면 자동으로 부족분 생산 후 출고됨(내부적으로 `produce_item`
  호출) — 버튼 하나로 여러 트랜잭션이 생길 수 있다는 것만 인지.

---

## 10단계. 등록/수정 폼 — 품목·레시피 관리 화면

우선순위가 낮으니 위 트랜잭션 버튼들이 잘 도는 걸 먼저 확인한 뒤 진행 추천.

- `POST /items` (품목 등록) — `item_id` 접두사(`RAW-`/`SEMI-`/`MENU-`)와 `category`가 안 맞으면
  400. 등록 폼에서 category 선택 시 접두사를 자동으로 붙여주면 이 오류를 원천 차단.
- `PATCH /items/{item_id}` (품목 수정) — `item_name`/`unit`/`required_stock`/`selling_price`만
  변경 가능. 재고량·원가는 여기로 못 바꿈(9단계 트랜잭션으로만 변경).
- `POST /recipes`, `DELETE /recipes/{menu}/{ingredient}` (레시피 등록/삭제)

---

## 11단계. 최종 체크리스트

- [ ] `/health` 200 확인
- [ ] 조회 API 최소 1개 화면 바인딩 확인
- [ ] 에러 매핑(`{=Result.detail}`) 일부러 실패시켜서 팝업 확인
- [ ] adjust → receive → produce → ship 순서로 트랜잭션 버튼 전부 정상 동작 확인
- [ ] 품목/레시피 등록 폼에서 접두사-category 불일치 케이스 막혔는지 확인
- [ ] (배포 URL 사용 시) 실제 운영 중 API 서버가 재시작/슬립되지 않는지 호스팅 플랜 확인
      (무료 플랜은 일정 시간 미사용 시 슬립되는 경우가 많아 첫 요청이 느리거나 타임아웃될 수 있음)
