# PLAN — gadgetcut_plan `shorts_plan.json` 가져오기 브리지 (확정 v1.0)

> 상태: **승인됨(옵션 B — 최소 브리지 + Pick JSON 옆 `shorts_plan.json` 자동 감지)** · 날짜: 2026-12-19 · 대상: v0.6.0
> 변경 1줄: 기존 Pick JSON v2·LLM 대본 경로를 그대로 두고, gadgetcut_plan가 만든 `shorts_plan.json`(+선택적 `plan_review.md`)을 GadgetCut 프로젝트로 변환해 들여오는 **가져오기 브리지**를 추가한다.
> 영향 3줄:
> - 참조 지점: `GadgetCut/Services/PickImportService.swift`(새 `ShortsPlanImportService` 병렬 추가), `GadgetCut/Models/Project.swift`(`Scene`에 선택 필드 `beat`·`keyword`·`planRef` 등 비파괴 추가), `GadgetCut/App/AppModel.swift`(프로젝트 생성 진입점), `GadgetCut/Views/ImportView.swift`(파일 선택·드롭), `GadgetCut/Views/FinishView.swift`·`ThumbnailStudioView.swift`(Side 필드 참고 패널).
> - 규칙·수치 정본: Pick JSON v2 스키마·기존 동작 불변(`docs/IMPORT.md`), `shorts_plan.json`은 `schema == "gadgetcut.shorts_plan.v1"`만 수용, `gadgetcut_plan` 측 계약 정본은 `gadgetcut_plan.md`. 버전 정본은 `project.yml`(`./tools/version.sh`만 사용). 가격·측정값·`×` 정규화 등 기존 AI 대본 규칙은 수정하지 않음.
> - 예외 조항: `promise`·`sourceRef`·`role: proof`·`plan_review.md`는 **참고용으로만 보존**하고 필수값으로 요구하지 않는다. 계획 레이아웃(`specCard`, `statHighlight`)은 "가능한 것만" 매핑하고 미지 값은 기본 레이아웃으로 폴백한다. 번들·외부 의존성 추가 금지.
> - [NEXT]: 모델(`Scene`·`Project` 선택 필드) → `ShortsPlanImportService` → `AppModel.importShortsPlan` → `ImportView` 자동 감지 UI → 테스트 순으로 구현하고 `./tools/version.sh minor`(0.6.0)·`docs/CHANGELOG.md`·`docs/IMPORT.md`를 갱신한다.

## 1. 배경과 문제

- 현재 GadgetCut 입력은 **Pick JSON v2 → (LLM 대본 또는 수동 편집) → TTS → 부제 → Export** 한 줄기다.
- `gadgetcut_plan` 파이프라인은 Pick JSON v2를 읽어 `shorts_plan.json`(씬 계획·훅/CTA 변형·썸네일 문구·설명문 포인트)과 `plan_review.md`(사실 원장·검수)를 만든다.
- 앱에는 `shorts_plan.json`을 받는 경로가 없어, GMKtec K12 파일럿은 10개 씬을 손으로 입력했다(문서화된 우회 절차).
- 목표: **Pick JSON v2와 기존 대본·TTS·Export 동작을 1비트도 바꾸지 않고**, `gadgetcut_plan` 산출물을 "외부 계획" 소스로 받아 장면·나레이션·자막·키워드·미디어 힌트·길이·썸네일 문구·설명문까지 한 번에 채운다.

## 2. `gadgetcut_plan` 산출물 → GadgetCut 매핑 초안

| `gadgetcut_plan`(`shorts_plan.json` / 부속) | GadgetCut 수용처 | 처리 |
|---|---|---|
| `schema`, `mode` | 가져오기 검증 | `gadgetcut.shorts_plan.v1`만 수용. 그 외는 오류(파일명·스키마 표시) |
| `title`, `product.name` | `Project.title` / `Product.name` | 그대로. `title` 없으면 `product.name` |
| `product.pickRef` | 기준 Pick JSON 연결 | 경로가 존재하고 읽히면 함께 로드, 아니면 파일 선택 프롬프트(선택) |
| `scenes[].id` | 장면 순서 | 배열 순서 기준, `id`는 참고 |
| `scenes[].text` | 씬 나레이션 | 그대로(기존 `×`→`x` 등 TTS 정규화는 렌더 단계에서 동일 적용) |
| `scenes[].subtitle` | 자막 텍스트 | 그대로 |
| `scenes[].keyword` | 키워드 | 신규 선택 필드로 보존 + 편집기 표시 |
| `scenes[].beat`, `kind`, `role` | 장면 메타 | `beat`·`kind` 보존, `role`은 참고(미지 값 무시) |
| `scenes[].mediaHint` (예: `pick.videos[0]`) | 미디어 배정 힌트 | 파싱 가능한 형태만 자동 매칭(이미지/영상 인덱스). 매칭 실패 시 미배정 + 안내 |
| `scenes[].durationHint` | 씬 길이(초) | TTS 생성 전 기본 길이로 사용, 생성 후 실제 음성 길이 우선 |
| `scenes[].layout` (`specCard`, `statHighlight` 등) | 씬 레이아웃 | 가능한 값만 기존 레이아웃으로 매핑, 미지 값은 기본 레이아웃 폴백 |
| `scenes[].visual`, `sourceRef` | 참고 메타 | 보존, UI는 접힘/툴팁. 필수 아님 |
| `promise` | 참고 | 프로젝트 메타에 보존, 화면 노출은 선택 |
| `hooks[]` (3종), CTA 변형 | 참고 패널 | "적용" 시 해당 씬 텍스트 교체(자동 덮어쓰기 안 함) |
| `thumbnailCopy[]` | 썸네일 문구 후보 | 마무리/썸네일 화면 후보 목록에 표시, 선택 적용 |
| 설명문 포인트 | 설명문 TXT 후보 | Export 설명문 초안에 반영(기존 형식 유지) |
| `plan_review.md` | 검수 참고 | 선택 첨부. 사실 원장(`sourceRef`) 확인용으로만 보존, 파싱 실패해도 가져오기 계속 |

### 기본값·누락 처리

- 필수: `schema`, `scenes[]`(1개 이상, 각 `text`). 나머지는 선택.
- `subtitle` 없으면 `text`를 자막으로 사용하지 않고 비움(또는 기존 자동 줄바꿈 로직에 맡김) — 구현 시 기존 기본값과 일치시킴.
- 알 수 없는 필드는 조용히 무시(전방 호환). 알 수 없는 `mediaHint`/`layout`/`role`은 경고만 남기고 진행.
- 가져오기 실패는 새 오류 코드(예: `E-IMP-PLAN-0001` 스키마 불일치, `E-IMP-PLAN-0002` 씬 없음)로 표시하고 기존 파일은 건드리지 않음.

## 3. 통합 방식 비교

| 옵션 | 내용 | 장점 | 단점 |
|---|---|---|---|
| **A. 최소 브리지 (추천)** | 가져오기 화면에 "`gadgetcut_plan` 계획(`shorts_plan.json`) 가져오기" 추가 → 검증·매핑 → 프로젝트 생성. Side 필드는 참고 패널·적용 버튼 | 기존 경로 무변경, 구현·검증 범위 작음, 파일럿 10씬 수동 입력 제거 | `gadgetcut_plan` 갱신 시 재가져오기(병합 아님) |
| **B. Pick JSON과 묶음 가져오기** | Pick JSON 옆에 `shorts_plan.json`이 있으면 자동 감지해 선택. Side 필드는 참고 패널·적용 버튼 | 클릭 수 적음 | 자동 규칙·예외 케이스 증가 |
| C. 채팅식/LLM 재생성 | 앱이 gadgetcut_plan를 호출하거나 LLM으로 계획 재작성 | 외부 도구 불필요 | 비용·일관성·범위 과다, 기존 AI 대본과 책임 중복 |

→ **A + B를 1차 범위로 채택**(B는 A의 자연스러운 입력 진입점). 자동 감지 규칙은 아래와 같다.

### 3-1. `shorts_plan.json` 자동 감지 규칙 (B)

- **감지 조건**: 가져오기 화면(또는 `openJSON(url)`에서 Pick JSON 로드 성공 직후)에서 Pick JSON 파일과 **같은 폴더**에 `shorts_plan.json`이 있고, 읽히며, 최상위 `schema == "gadgetcut.shorts_plan.v1"`일 때만 "`gadgetcut_plan` 계획 감지됨" 카드로 노출한다.
- **감지 시 UX**: 자동으로 적용하지 않는다. 기존 Pick JSON 가져오기 결과·편집을 보존하기 위해 `gadgetcut_plan 가져오기` 버튼을 표시하고, 사용자가 클릭할 때만 `ShortsPlanImportService` 경로로 전환한다.
  - 현재 프로젝트가 이미 계획으로 생성됐고 편집이 있으면 기존 덮어쓰기 확인 다이얼로그를 재사용한다.
  - 계획을 먼저 가져온 경우 `product.pickRef`가 존재하고 읽히면 Pick JSON을 자동 연결하고, 없으면 파일 선택을 요청하지 않고 `Pick JSON 연결` 버튼(선택)만 표시한다.
- **수동 진입**: 감지가 안 되어도 "`gadgetcut_plan` 계획 파일 선택…"으로 `shorts_plan.json`을 직접 선택하거나 드롭할 수 있다.
- **충돌/누락 시 동작**:
  - 같은 폴더에 `shorts_plan.json`이 없거나 JSON 파싱 실패·스키마 불일치면 자동 감지 카드를 띄우지 않고, 수동 경로로 가져오면 각각 `E-IMP-PLAN-0001` 또는 파싱 오류로 기존 파일을 건드리지 않고 실패한다.
  - 폴더에 후보가 하나뿐이면 그 파일을 사용한다(다수 후보는 자동 감지하지 않음).
  - `plan_review.md`는 자동 적용하지 않고, 같은 폴더에 있으면 첨부 체크박스 기본 ON으로 표시하며 사용자가 해제할 수 있다.
- **프로젝트 저장 시**: `shorts_plan.json` 내용은 프로젝트에 변환·보존하고, 원본 폴더 경로에 대한 의존은 두지 않는다.

## 4. 구현 단계(승인 후)

1. **모델**: `Project.swift`에 `Scene` 선택 필드(`beat`, `kind`, `role`, `keyword`, `layoutHint`, `visual`, `sourceRef`)와 프로젝트 메타(`promise`, `planSchema`, `hooks`, `ctaVariants`, `thumbnailCopy`, `descriptionPoints`, `planReviewText`) 추가. Codable 기본값으로 기존 파일 하위 호환.
2. **서비스**: `ShortsPlanImportService` — 디코딩·검증·매핑·미디어 힌트 해석. `PickImportService`는 수정하지 않음.
3. **AppModel**: `importShortsPlan(from:)` 추가 → 프로젝트 생성·저장·미디어 resolve 재사용.
4. **UI**: `ImportView`에 파일 선택/드롭 항목 추가(기존 수집 미디어 추가 UI와 분리), 가져오기 결과 요약(씬 수, 매핑 실패 경고). `FinishView`/`ThumbnailStudioView`에 Side 참고 패널.
5. **테스트**: GMKtec K12 실제 JSON 픽스처로 10씬 매핑, 누락 필드, 알 수 없는 스키마, 미지 layout/mediaHint, 기존 Pick JSON v2 회귀.
6. **마무리**: `./tools/version.sh minor`(0.6.0), `docs/CHANGELOG.md`, `docs/IMPORT.md`(가져오기 절차), `pilot/PILOT.md`의 수동 입력 절차를 브리지 절차로 대체 안내.

## 5. 확인이 필요한 결정 (정리됨)

1. ~~옵션 A로 진행할지~~ → **A+B(옵션 B)로 확정**. 자동 감지는 §3-1 규칙대로 "감지 카드 + 버튼", 자동 적용 안 함.
2. `hooks`/`ctas` 변형의 "적용"은 **수동 버튼**으로 두고 첫 항목 자동 선택 안 함(자동 덮어쓰기 금지).
3. `plan_review.md` 첨부는 **선택**(같은 폴더에 있으면 기본 ON, 해제 가능). 파싱 실패해도 가져오기 계속.
