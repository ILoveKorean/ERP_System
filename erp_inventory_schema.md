# 소상공인 ERP - 재고관리 DB 스키마 (Phase 1)

> 개발 순서: 1. 순정 ERP 시스템 구축 → 2. 지식그래프 + LLM 자기튜닝 도입
> 본 문서는 **Phase 1(순정 ERP)** 확정 스키마.

---

## 1. Item Master (품목마스터)

| 필드 | 타입 | 설명 |
|---|---|---|
| item_id | PK, string | 고유 ID (Phase 2에서 그래프 노드 ID로 그대로 재사용) |
| item_name | string | 품목명 |
| category | enum | 원자재 / 반제품 / 완제품 |
| unit | string | 개, kg, ml 등 |
| current_stock | number | 현재 재고 |
| required_stock | number | 필요 재고 (초기 수기 입력, Phase 2부터 자동 조정) |
| unit_cost | number | 대표 원가 (이동평균법으로 트랜잭션에서 파생/갱신됨) |

## 2. Recipe Master (레시피 마스터)

| 필드 | 설명 |
|---|---|
| menu_item_id | 완제품 ID (FK → Item Master) |
| ingredient_item_id | 원재료 ID (FK → Item Master) |
| qty_per_unit | 완제품 1개당 소모량 |

## 3. Stock Transaction (입출고)

| 필드 | 설명 |
|---|---|
| transaction_id | 고유 ID |
| item_id | FK → Item Master |
| type | 입고 / 출고 / 조정 |
| qty | +/- 수량 |
| transaction_date | 날짜 + 요일 저장 |
| unit_price | 해당 거래의 실제 단가 |
| note | 자유 기입 |

---

## 설계 노트

### unit_cost (Master) vs unit_price (Transaction)
- `unit_price`: 개별 거래 건에서 실제 발생한 단가 (매번 다를 수 있음)
- `unit_cost`: 현재 시점 대표 원가, 트랜잭션의 unit_price들로부터 이동평균법으로 파생

```
신규 unit_cost = (기존재고량 × 기존unit_cost + 입고량 × 신규 unit_price)
                 / (기존재고량 + 입고량)
```
출고 트랜잭션의 unit_price는 출고 시점 Master unit_cost를 스냅샷 기록 (COGS 계산용).

### reorder_point 미도입
`required_stock` 대비 임계값(흰/주황/빨강 색상 로직)이 사실상 재주문점 역할을 겸함. 별도 필드 없이 통합. 추후 리드타임이 긴 품목에 대한 조기 경고가 필요해지면 분리 고려.

### 제외한 필드와 이유
| 필드 | 제외 이유 |
|---|---|
| supplier_id | 자동 발주 기능 범위 밖 (현재는 추적/예측만) |
| lead_time_days | 예측 범위가 "다음날"뿐이라 불필요 |
| created_at / updated_at (Master) | 트랜잭션 로그가 전체 이력을 타임스탬프로 보존하므로 중복 |
| 재고상태 스냅샷 테이블 | 소상공인 규모(품목 수 적음)에서는 조회 시 즉석 계산으로 충분, 캐싱은 과한 최적화 |

### Phase 2 호환을 위해 지금 반영한 설계 포인트
1. `item_id`를 자연키로 고정 → 이후 Neo4j 노드 ID로 그대로 승격
2. Recipe Master를 관계형으로 Phase 1부터 구축 → 이후 `(:Menu)-[:NEEDS]->(:Ingredient)` 그래프 엣지 변환이 단순 export/import
3. 트랜잭션 로그를 delta(증감분) 단위로 완전 보존 → Phase 2의 history 롤링 배열/지수평활 계산이 이 로그를 그대로 재사용
4. 자기튜닝 파라미터(smoothing_alpha, safety_stock_factor 등)는 Phase 1 스키마에 넣지 않음 → Phase 2 도입 시점에 추가
