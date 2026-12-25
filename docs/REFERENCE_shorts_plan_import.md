# REFERENCE — gadgetcut_plan `shorts_plan.json` 가져오기 브리지 참고 자료

> **대상**: GadgetCut v0.6.0 (`docs/plans/PLAN_gadgetcut_plan_shorts_plan_import.md` 승인 v1.0 구현용)
> **작성**: 2026-12-19
> **성격**: 입력 계약·스키마·파일럿 데이터·모델 매핑·수용 기준 참고 자료 (새 요구사항 추가 아님)
> **관련**: `AGENTS.local.md`, `docs/IMPORT.md`, `docs/plans/PLAN_gadgetcut_plan_shorts_plan_import.md`, `docs/SCRIPT.md`

**변경 1줄:** GadgetCut이 gadgetcut_plan `shorts_plan.json` v1을 프로젝트로 들여오는 브리지를 구현할 때 필요한 계약·예제·파일럿·매핑·수용 기준을 한 문서에 모은다.

**영향 3줄:**
- **참조 지점:** `GadgetCut/Services/PickImportService.swift`(수정하지 않고 병렬로 `ShortsPlanImportService.swift` 추가), `GadgetCut/App/AppModel.swift`(`openJSONPanel`·`openJSON`·`load(payload:)` 옆에 `importShortsPlan(from:)`), `GadgetCut/Models/Project.swift`(`Scene`·`VariantSet`·`Project` 선택 필드와 `ImportReport`/`ImportCheck`), `GadgetCut/Views/ImportView.swift`(파일 선택·자동 감지 카드), `GadgetCut/Views/FinishView.swift`·`ThumbnailStudioView.swift`(참고 패널)
- **규칙·수치 정본 위치:** 입력 계약은 gadgetcut_plan `shorts_plan.schema.json`(v1), 제작·Export·TTS·자막·BGM 정본은 GadgetCut `docs/IMPORT.md`·`docs/SCRIPT.md`·사용자 설정. 파일럿 요구사항 정본은 gadgetcut_plan `pilot/PILOT.md` §6. 렌더러·Remotion·TTS·Export 경로와 기존 Pick JSON v2 동작은 **변경하지 않는다**.
- **예외 조항:** `promise`·`sourceRef`·`role: proof`·`beat`·`plan_check.md`는 참고 메타로 보존하되 GadgetCut 렌더 입력으로 강제하지 않는다. 미지 `layout`·`mediaHint`는 기본값으로 폴백하고 가져오기를 막지 않는다. 번들·외부 의존성 추가 금지, 새 화면/리디자인은 HTML 목업 승인 후 구현.

**[NEXT]** 구현 순서: 모델 선택 필드 → `ShortsPlanImportService`(디코딩·검증·매핑) → `AppModel.importShortsPlan` → `ImportView` 자동 감지/파일 선택 + 결과 요약 → GMKtec K12 픽스처로 테스트.

---

## 0. 한눈에 보기

### 0.1 역할 분담

| 주체 | 담당 | 산출물 |
|---|---|---|
| `gadgetcut_plan` 스킬 | 상품 조사 → 기획·대본·카피·검수 | `shorts_plan.json` (+ 검증 기록 `plan_check.md`) |
| GadgetCut | 미디어·렌더·TTS·자막·BGM·Export | 프로젝트, MP4 + SRT + TXT + PNG |

gadgetcut_plan 스킬을 GadgetCut 내부로 이식하지 않는다. GadgetCut은 `shorts_plan.json`을 **읽어서 프로젝트로 변환하는 얇은 브리지**만 추가한다.

### 0.2 참고 파일 절대 경로

| 용도 | 경로 |
|---|---|
| 입력 계약 JSON Schema (정본) | `/Users/lee/Documents/AGENTS-00/_workspace/development/prompts/shorts_studio_gadgetcut/shorts_plan.schema.json` |
| 형식 예시 (Aurora) | `/Users/lee/Documents/AGENTS-00/_workspace/development/prompts/shorts_studio_gadgetcut/shorts_plan.example.json` |
| 설계 정본 v2.1 (§5 계약·§8 파일럿) | `/Users/lee/Documents/AGENTS-00/_workspace/development/prompts/shorts_studio_gadgetcut/shorts_studio_gadgetcut.md` |
| 파일럿 안내·브리지 요구사항 §6 | `/Users/lee/Documents/AGENTS-00/_workspace/development/prompts/shorts_studio_gadgetcut/pilot/PILOT.md` |
| **채택 GMKtec K12 10씬 계획** | `GadgetCutTests/Fixtures/GadgetcutPlan/shorts_plan.json` |
| 계획 검증·수정 판정 기록 | `GadgetCutTests/Fixtures/GadgetcutPlan/plan_check.md` |
| `gadgetcut_plan` 스킬 (참고) | `/Users/lee/Documents/AGENTS-00/_workspace/development/prompts/shorts_studio_gadgetcut/gadgetcut_plan.md` |
| 파일럿 입력 Pick JSON v2 | `/Users/lee/Documents/AGENTS-00/_workspace/sample/PicJson-Sample.json/GMKtec K12.json` |

### 0.3 변경 범위

- **포함:** `shorts_plan.json` 선택/자동 감지 UI, 스키마·게이트 검증, `Project` 변환, 메타 보존, 결과 요약(오류·경고), 참고 패널(훅·CTA·썸네일 카피·설명 포인트·계획 검토문).
- **제외(불변):** 렌더러·Remotion(해당 시)·Export 파이프라인, TTS·자막·BGM 설정, `ScriptService`/`ScriptQuality`, `PickImportService`의 기존 Pick JSON v2 검증·변환, LLM 대본 생성 경로.
- `shorts_plan.json`에는 렌더·TTS·자막·BGM 설정이 없다. 해당 값은 전부 GadgetCut 사용자 설정이 정본이다.

---

## 1. 입력 계약 버전과 파일 선택 흐름

### 1.1 버전

- `schema`가 정확히 `"gadgetcut.shorts_plan.v1"`인 파일만 가져온다. 다른 schema·누락은 차단하고 오류 목록에 `schema` 필드 경로를 표시한다.
- `mode`는 v1에서 `"product"`만 허용한다. 홍보·라운드업 모드는 후속. `sourceRef`에 `promo.*`는 없다.
- `signed`/서명 없음. 로컬 JSON 파일 텍스트만 읽는다. 네트워크 호출·LLM 호출 없음.

### 1.2 가져오기 진입점 (기존 PLAN v1.0 방향 유지)

1. **수동 선택:** `ImportView`의 기존 JSON 열기와 분리된 항목(예: "`gadgetcut_plan` 계획 열기")으로 `shorts_plan.json`을 고른다.
2. **자동 감지:** Pick JSON 옆(같은 폴더)에 `shorts_plan.json`이 있으면 감지 카드 + 가져오기 버튼을 **표시만** 한다. 자동 적용하지 않는다.
3. **같은 폴더의 계획 검토문:** `plan_check.md`가 있으면 첨부 체크박스 기본 ON. 해제 가능. 읽기 실패·파싱 실패해도 가져오기는 계속한다.
   - 주의: GadgetCut `PLAN_gadgetcut_plan_shorts_plan_import.md`는 파일명을 `plan_review.md`로 적었지만, **채택본 폴더의 실제 파일명은 `plan_check.md`**다. 둘 다 인식하거나 `plan_check.md`로 맞춘다.
4. **Pick JSON 연결:** `product.pickRef`가 가리키는 Pick JSON v2를 기존 `PickImportService` 경로로 1회 로드한다.
   - 해석 순서: `shorts_plan.json`이 있는 폴더 기준 상대 경로 → 절대 경로.
   - 못 찾으면 파일 선택 대화상자로 Pick JSON을 요청한다. 취소하면 가져오기 취소.
   - Pick JSON 검증은 기존 규칙(v=2, title 비어 있지 않음, images+videos ≥ 1)을 그대로 재사용한다.

---

## 2. `shorts_plan` v1 구조

정확한 min/max·pattern은 `shorts_plan.schema.json` 원문이 정본이다. 아래는 요약이다.

### 2.1 최상위 필드

`additionalProperties: false`. required: `schema`, `mode`, `promise`, `title`, `product`, `scenes`, `hooks`, `ctas`, `thumbnailCopy`, `descriptionPoints`.

| 필드 | 타입 | 필수 | 제약·의미 | GadgetCut 처리 |
|---|---|---|---|---|
| `schema` | string | ✔ | `"gadgetcut.shorts_plan.v1"` 고정 | 버전 확인, 메타 `planSchema` |
| `mode` | string | ✔ | `"product"` 고정 | 메타 보존 |
| `promise` | string | ✔ | 1~140자, 한 편이 증명하는 JTBD 한 문장 | 프로젝트 메타 보존(표시용) |
| `title` | string | ✔ | 1~80자, 프로젝트/영상 제목 | `Project.title` |
| `product.pickRef` | string | ✔ | Pick JSON v2 경로(상대/절대) 또는 URL | Pick JSON 로드·미디어 해석 |
| `product.name` | string | ✔ | Pick JSON `title`과 일치 권장 | 불일치 시 경고 |
| `scenes` | array | ✔ | 3~12개. `kind=hook` ≥1, `kind=cta` ≥1 (스키마 `allOf`) | `Project.scenes` |
| `hooks` | string[] | ✔ | 3~5개, 각 1~140자. 장면 1 훅 대안 | `Project.variants.hooks` |
| `ctas` | string[] | ✔ | 2~4개, 각 1~140자. 마지막 CTA 대안 | `Project.variants.ctas` |
| `thumbnailCopy` | string[] | ✔ | 정확히 3개, 각 1~40자. 썸네일 카피 후보 | 프로젝트 메타 보존 + 참고 패널 |
| `descriptionPoints` | string[] | ✔ | 3~4개, 각 1~200자. 설명란 사실 포인트 | 프로젝트 메타 보존 + 참고 패널 |

### 2.2 `scenes[]` 항목

`additionalProperties: false`. required: `id`, `beat`, `kind`, `role`, `text`, `sourceRef`.

| 필드 | 타입 | 필수 | 제약·의미 | GadgetCut 처리 |
|---|---|---|---|---|
| `id` | integer | ✔ | 1부터 연속된 장면 번호 | 순서 기준, 메타 보존 |
| `beat` | string | ✔ | `hook`·`tension`·`proof1`·`proof2`·`proof`·`value`·`loop` | 렌더 미사용. 메타 보존 |
| `kind` | string | ✔ | `hook`·`feature`·`price`·`cta` | `Scene.kind` (기존 `SceneKind`) |
| `role` | string | ✔ | `hook`·`feature`·`proof`·`price`·`cta` | `Scene.role` (기존 `SceneRole`) |
| `layout` | string | – | `specCard`·`comparison`·`statHighlight`·`topHook` | 지원 시 `Scene.layout`, 미지 값은 기본 레이아웃+경고 |
| `text` | string | ✔ | 1~140자, TTS 나레이션 | `Scene.text` |
| `subtitle` | string | – | 80자 이내, 화면 자막 **제안값** | `Scene.subtitle` (GadgetCut 자막 프리셋이 스타일 결정) |
| `keyword` | string | – | 강조 키워드 | `Scene.keyword` |
| `visual` | string | – | 연출 메모(사실 아님) | 메타 보존만. 렌더 미사용 |
| `mediaHint` | string | – | `pick.images[i]` 또는 `pick.videos[i]` 형식 | Pick 미디어 → `Scene.mediaID` |
| `sourceRef` | string | ✔ | 아래 패턴 | 참고 보존 + 실존 여부 게이트 |
| `durationHint` | number | – | 초 단위 길이 힌트 (파일럿 합 37초) | 씬 길이 힌트로 반영(모델 지원 시), 아니면 메타 보존 |

`sourceRef` 형식(스키마 패턴):
`^(pick\.[A-Za-z][A-Za-z0-9]*(\[[0-9]+\])?|scene\.[0-9]+|framing\.(pain|cta))$`

허용 의미:
- `pick.title`·`pick.brand`·`pick.priceText`·`pick.rating`·`pick.description`·`pick.features[i]`·`pick.aiSummary[i]` 등 Pick JSON의 실제 필드
- `scene.<id>`: 앞에 나온 장면의 id
- `framing.pain`·`framing.cta`: 사실이 아닌 연출용 출처

---

## 3. 검증 — JSON Schema + 브리지 게이트

### 3.1 JSON Schema로 바로 걸리는 것

- 필수 필드 누락, `additionalProperties: false` 위반(모르는 필드 포함)
- `schema`·`mode` 불일치, enum 밖의 `beat`·`kind`·`role`·`layout`
- 문자열 길이(`promise` 140, `title` 80, `text`/`hooks`/`ctas` 140, `subtitle` 80)
- `scenes` 3~12개, `hooks` 3~5개, `ctas` 2~4개
- `kind=hook` 또는 `kind=cta`가 하나도 없음 (스키마 `allOf.contains`)
- `id` 정수 ≥ 1, `sourceRef` 패턴 위반(`promo.*` 포함)
- `product.pickRef`/`product.name` 빈 문자열

### 3.2 JSON Schema로 표현 안 되는 브리지 게이트

`ShortsPlanImportService.validate`에서 스키마 검증 뒤에 확인한다. 결과는 `ImportReport`/`ImportCheck`(`titleKey: import.check.*`, severity `.ok/.warning/.error`, en/ko 문자열)로 남긴다. **`.error`가 1건 이상이면 가져오기 차단, `.warning`은 표시 후 진행.**

| # | 게이트 | 판정 | 비고 |
|---|---|---|---|
| G1 | `scenes[].id`가 1..N 연속·중복 없음 | `.error` | JSON Schema로 불가 |
| G2 | `scenes`에 `kind: price` 존재 | `.warning` | 가격 근거가 없으면 알림 |
| G3 | `beat` 기본 순서 `hook → tension → proof1 → proof2 → (proof*) → value → loop` 유지. `tension` 없음은 허용. `aiSummary` 3개 이상이면 `proof` 개수·배치가 비트 수와 맞는지 | `.warning` | 계획 품질 게이트. 렌더를 막지 않음 |
| G4 | `sourceRef` 실존 확인: `pick.<field>[i]`가 Pick JSON에 존재(인덱스 범위 포함), `scene.<id>`가 존재하는 씬을 가리킴, `framing.pain`/`framing.cta` 허용 | `.error` | 존재하지 않는 근거 인용 차단 |
| G5 | `product.name` == Pick JSON `title` | `.warning` | 불일치 안내 |
| G6 | `beat: proof` 씬의 `role`이 `proof`이고 `kind`가 `feature`인지 | `.warning` | 계획 규약 확인 |
| G7 | R6 숫자 규칙: 씬 `text`에 숫자 토큰이 2개 이상이면 경고. 단 모델명·규격명에 붙은 숫자(`Ryzen 7 H 255`, `Wi-Fi 6E`, `블루투스 5.2`)는 이름 하나로 세어 제외 | `.warning` | `gadgetcut_plan` 검수 항목. 가져오기 차단 아님 |
| G8 | `mediaHint` 인덱스가 Pick JSON의 images/videos 범위 안인지 | `.warning` | 초과·누락 시 `mediaID = nil`로 진행 |
| G9 | `durationHint` 합계가 GadgetCut 허용 씬 길이 안인지 | `.warning` | 초과 시 기본 길이 사용 |

> 원칙: GadgetCut은 계획의 **품질을 대신 판단해 차단하지 않는다**. 구조·사실 인용 오류(G1·G4·스키마)만 차단하고, 나머지는 경고로 보여 사용자가 결정하게 한다.

---

## 4. GadgetCut 모델·파일 매핑

### 4.1 프로젝트 단위

| `shorts_plan.json` | GadgetCut | 규칙 |
|---|---|---|
| `schema` | 프로젝트 메타 `planSchema` | `"gadgetcut.shorts_plan.v1"` |
| `mode` | 프로젝트 메타(선택) | `"product"` |
| `title` | `Project.title` | 그대로 |
| `promise` | 프로젝트 메타 `promise` | 표시·보존용 |
| `product.pickRef` | (해석 후) `Project.products` + `Project.scenes[].mediaID` | Pick JSON 1회 로드 후 기존 변환 재사용 |
| `hooks` | `Project.variants.hooks` | `[String]` 그대로, 순서 유지 |
| `ctas` | `Project.variants.ctas` | `VariantSet.ctas` 그대로, 순서 유지 |
| `thumbnailCopy` | 프로젝트 메타 `thumbnailCopy` | 자동으로 `thumbnailDesigns`를 덮어쓰지 않음 |
| `descriptionPoints` | 프로젝트 메타 `descriptionPoints` | Export 설명문 규칙 변경 없음, 참고 패널 표시 |
| `plan_check.md` | 프로젝트 메타 `planReviewText`(또는 동등 필드) | 선택. 원문 텍스트 보존, 파싱·자동 적용 없음 |

새 프로젝트 기본값은 기존 Pick JSON 가져오기 경로(`prepareForNewDocument`·새 프로젝트 설정)를 따른다. 종횡비(9:16), 스타일 프리셋, 목소리, 자막 스타일, BGM, 아웃트로 등은 **GadgetCut 사용자 설정을 그대로 둔다**. `shorts_plan.json`에서 덮어쓰지 않는다.

### 4.2 장면 단위

| `scenes[i]` | `Scene` | 규칙 |
|---|---|---|
| `id` | 순서·메타 | 배열 순서 유지, 원본 id 보존 |
| `kind` | `Scene.kind` | `hook`/`feature`/`price`/`cta` → 기존 `SceneKind` 동일 이름 |
| `role` | `Scene.role` | `hook`/`feature`/`proof`/`price`/`cta` → 기존 `SceneRole` 동일 이름 |
| `layout` | `Scene.layout` | `specCard`/`comparison`/`statHighlight`/`topHook` 중 GadgetCut이 가진 값만 직접 매핑. 미지·미지원 값은 기본 레이아웃 + 경고 |
| `text` | `Scene.text` | 그대로 (≤140자) |
| `subtitle` | `Scene.subtitle` | 있으면 제안값으로 넣되 자막 프리셋·스타일은 건드리지 않음. 없으면 nil |
| `keyword` | `Scene.keyword` | 그대로 |
| `durationHint` | 씬 길이 | GadgetCut `Scene`에 길이 필드가 있으면 반영, 없으면 메타 보존 |
| `visual` | 프로젝트 메타 또는 Scene 선택 필드 | 렌더 미사용. 보존만 |
| `beat` | 프로젝트 메타 또는 Scene 선택 필드 | 렌더 미사용. **`Scene` 필수값 아님**. 보존만 |
| `sourceRef` | 프로젝트 메타 또는 Scene 선택 필드 | 렌더 미사용. G4 검증 후 보존 |
| `mediaHint` | `Scene.mediaID` | 아래 4.3 |

`beat`·`sourceRef`·`visual`은 렌더러·LayoutEngine·Exporter가 읽지 않는다. GadgetCut `PLAN_gadgetcut_plan_shorts_plan_import.md`처럼 `Scene` 선택 필드로 두어도 되고, 프로젝트 메타 sidecar에 두어도 된다. 둘 중 하나로 일관되게 보존하고 Codable 기본값으로 기존 프로젝트 파일과 하위 호환을 유지한다.

### 4.3 `mediaHint` → `mediaID` 해석

1. `product.pickRef`로 로드한 Pick JSON의 `images[]`/`videos[]`를 기존 Pick 가져오기 미디어 목록과 동일한 순서로 만든다.
2. `pick.images[i]` → images[i]의 다운로드/캐시된 `MediaAsset`, `pick.videos[i]` → videos[i]의 `MediaAsset`.
3. 매칭되면 `Scene.mediaID = asset.id`.
4. 인덱스 초과·미디어 없음·매칭 실패 → `Scene.mediaID = nil`로 두고 경고 1건. 가져오기 전체는 진행한다.
5. `mediaHint` 없음 → `mediaID = nil`. 기존 Pick 가져오기처럼 장면별 미디어를 자동 분배하지 않는다(계획이 지정한 것만).

### 4.4 변형(훅·CTA) 적용

- `hooks` → `variants.hooks`, `ctas` → `variants.ctas`로 저장한다. `selectedHook = 0`, `selectedCTA = 0`은 GadgetCut 기본 선택일 뿐 **씬 텍스트를 자동으로 덮어쓰지 않는다**.
- 첫 장면 `text`와 마지막 장면 `text`는 계획의 원문을 유지한다.
- `FinishView` 참고 패널에 훅/CTA/썸네일 카피/설명 포인트/계획 검토문을 보여주고, 변형 "적용"은 사용자가 버튼을 눌러야 반영한다(PLAN 결정 사항).

### 4.5 저장 시 보존

- 프로젝트 저장 시 변환된 씬·메타를 프로젝트 파일 안에 보존하고 **원본 폴더·원본 계획 파일에 대한 의존을 두지 않는다**. 원본 경로는 참고 문자열로만 남겨도 된다.
- 미디어 파일은 기존 Pick 가져오기와 같은 방식으로 프로젝트가 관리(캐시/복사)한다.
- 계획 JSON의 모든 필드를 잃지 않는다: `promise`, `beat`, `sourceRef`, `visual`, `thumbnailCopy`, `descriptionPoints`, `product.pickRef`, `planSchema`, `planReviewText`.

---

## 5. GadgetCut 현재 코드 진입점 (2026-12-19 기준)

| 파일 | 기존 요소 | 브리지에서 할 일 |
|---|---|---|
| `GadgetCut/Services/PickImportService.swift` | `decode`·`validate`·`makeProduct`·`makeProject(from:)`·`sampleJSON`; `ImportReport`/`ImportCheck`(`titleKey: import.check.*`, severity `.ok/.warning/.error`) | 수정하지 않음. 병렬 `ShortsPlanImportService.swift`에 `decode`·`validate`·`makeProject(from:pick:)` 추가. 같은 `ImportReport`/`ImportCheck`·`Localizable.strings`(en/ko) 사용 |
| `GadgetCut/Models/Project.swift` | `SceneKind`(hook/feature/price/cta/intro/outro), `SceneRole`(hook/feature/proof/price/cta/intro/outro), `SceneLayout`(specCard/comparison/statHighlight/topHook 등), `VariantSet`(hooks/ctas/selectedHook/selectedCTA/exportAllCombinations/label/combinations), `Scene`(text 140자, subtitle ≤80자, keyword, mediaID, mediaStart, imageScale 등), `Project`(title, aspect, stylePresetID, voiceProfileID, subtitle, overlay, variants, products, scenes, thumbnailDesigns, intro/outro, bgm, aspectContents 등) | 선택 필드·메타 필드를 Codable 기본값과 함께 추가(기존 파일 하위 호환). 렌더 필드 의미 변경 금지 |
| `GadgetCut/App/AppModel.swift` | `openJSONPanel()`(NSOpenPanel, `.json`, 단일 선택), `openSampleJSON()`, `openRoundupPanel()`, `openJSON(_:)` → decode/validate → `load(payload:)` → `PickImportService.makeProduct`/`makeProject`, `prepareForNewDocument()`, 새 프로젝트에 `aspect`·`stylePresetID`·`outputFolder`·`voiceProfileID`·`applyIntroOutroDefaults` 적용 | `importShortsPlan(from:)` 추가 → `ShortsPlanImportService` 검증·Pick JSON 로드·프로젝트 생성·저장. 기존 JSON 가져오기 경로는 그대로 둠 |
| `GadgetCut/Views/ImportView.swift` | `openJSONPanel`/`openRoundupPanel`/`openSampleJSON` 버튼 | "`gadgetcut_plan` 계획 열기" 파일 선택 + Pick JSON 옆 `shorts_plan.json` 자동 감지 카드 + 가져오기 결과 요약(오류·경고·매핑된 미디어 수) + `plan_check.md` 첨부 체크박스 |
| `GadgetCut/Views/FinishView.swift`·`ThumbnailStudioView.swift` | 기존 편집 UI | Side 참고 패널(읽기 전용 + 변형 적용 버튼). 화면 재디자인 금지 |

추가 규칙(`AGENTS.local.md`):
- UI 문자열은 en/ko 동시에 `Localizable.strings`에 추가(`import.check.*` 네이밍 유지).
- 외부 바이너리·패키지·모델 번들 추가 금지.
- 신규 화면이나 리디자인이 필요하면 HTML 목업 승인 후 구현. 기존 `ImportView`에 항목 추가는 기존 패턴을 따른다.
- 버전은 `project.yml` 정본, `./tools/version.sh`만 사용. `PLAN_gadgetcut_plan_shorts_plan_import.md` 기준 v0.6.0 → `./tools/version.sh minor`.
- `docs/CHANGELOG.md`, `docs/IMPORT.md`(가져오기 절차), `pilot/PILOT.md`의 수동 절차 대체 안내를 마무리 단계에서 갱신.

---

## 6. 파일럿 입력과 기대 결과

### 6.1 입력

- Pick JSON v2: `/Users/lee/Documents/AGENTS-00/_workspace/sample/PicJson-Sample.json/GMKtec K12.json`
  - `images` 7개, `videos` 1개, `aiSummary` 7개
- 계획: `GadgetCutTests/Fixtures/GadgetcutPlan/shorts_plan.json`
  - `schema`: `gadgetcut.shorts_plan.v1`, `mode`: `product`
  - 장면 **10개** (GadgetCut 허용 3~12 안), `durationHint` 합계 **37초**
  - `beat` 구성: `hook` 1, `proof1` 1, `proof2` 1, `proof` 5(`aiSummary` 7비트 확장), `value` 1, `loop` 1 — `tension` 없음(허용)
  - `kind`: hook 1, feature 7, price 1, cta 1
  - 씬 2·3: `layout: specCard` / 씬 9: `kind: price`, `layout: statHighlight`, `sourceRef: pick.priceText`
  - 씬 1·10: `mediaHint: pick.videos[0]` / 씬 10: `kind: cta`, `sourceRef: framing.cta`
  - `mediaHint`: `pick.images[0]`~`pick.images[6]`, `pick.videos[0]` (씬 1·10이 영상 0 공유, 씬 9가 이미지 0 재사용)
  - `hooks` 3개, `ctas` 2개, `thumbnailCopy` 3개, `descriptionPoints` 4개
- 검증 기록: `GadgetCutTests/Fixtures/GadgetcutPlan/plan_check.md` (검증 0건으로 채택된 계획)

### 6.2 기대 가져오기 결과

- 씬 10개 프로젝트 1개 생성, 오류 0건
- `Project.title` = 계획의 `title`, 각 씬 `text`·`subtitle`·`keyword`·`kind`·`role`·`layout` 반영
- 미디어: 이미지 7개 + 영상 1개가 10개 씬의 `mediaHint`에 매핑(인덱스 중복 허용: 씬 9가 `images[0]`을 다시 쓸 수 있음)
- `variants.hooks` 3개, `variants.ctas` 2개
- 메타: `promise` 1개, `thumbnailCopy` 3개, `descriptionPoints` 4개, 씬별 `beat`·`sourceRef`·`visual` 보존
- `plan_check.md`를 첨부한 경우 원문 보존, 미첨부여도 가져오기 성공
- 10씬·37초 분량을 GadgetCut 기본 파이프라인(렌더·TTS·자막·BGM·Export)으로 수정 없이 재생·Export 가능

---

## 7. 수용 기준 (파일럿)

`pilot/PILOT.md` §6의 GadgetCut 브리지 요구사항 기준.

| # | 시나리오 | 기대 결과 |
|---|---|---|
| A1 | 채택 `GadgetCutTests/Fixtures/GadgetcutPlan/shorts_plan.json` + `GMKtec K12.json` 가져오기 | 오류 0, 10씬 프로젝트 생성, 위 6.2 충족 |
| A2 | 같은 폴더에 Pick JSON과 `shorts_plan.json` 배치 | ImportView에 감지 카드 표시, **자동 적용 안 함**, 버튼 클릭 시 가져오기 |
| A3 | `plan_check.md` 존재 | 첨부 체크박스 기본 ON, 해제 시 미첨부; 내용은 보존만 |
| A4 | 의도적 **스키마 오류** 1건(예: 필수 `sourceRef` 누락 또는 `schema` 값 오타) | 가져오기 차단, 필드 경로가 포함된 오류 목록 표시(en/ko) |
| A5 | 의도적 **게이트 오류** 1건(예: `sourceRef: "pick.aiSummary[99]"` 또는 중복 `id`) | 가져오기 차단, 문제 목록에 해당 게이트 오류 표시 |
| A6 | `mediaHint` 인덱스 초과 1건 | 가져오기 진행, `Scene.mediaID = nil`, 경고 표시 |
| A7 | 알 수 없는 `layout` 값 1개(스키마 밖 값이므로 스키마 오류로 잡히면 A4로 검증. 스키마가 허용하는 미지원 값이면) | 기본 레이아웃으로 폴백 + 경고, 가져오기 계속 |
| A8 | 기존 Pick JSON v2 가져오기 3경로(링크·JSON 파일·라운드업) + 기존 프로젝트 파일 열기 | 회귀 없음. `PickImportService` 동작 불변, 새 필드 없는 프로젝트도 정상 디코딩 |
| A9 | 변형·참고 패널 | `hooks`/`ctas` 저장되나 첫 항목이 씬 텍스트를 자동 덮어쓰지 않음. "적용"은 수동 버튼 |
| A10 | 빌드·검증 | 신규 단위 테스트 통과 + 기존 테스트 회귀 없음 + Debug/Release 빌드 성공, en/ko 문자열 누락 없음 |

### 7.1 자동 테스트 계획

- **서비스 단위:** 실제 파일 픽스처(`GadgetCutTests/Fixtures/GadgetcutPlan/shorts_plan.json`, `GMKtec K12.json`)로 10씬 매핑·미디어 7+1 매핑·훅 3/CTA 2/썸네일 3/설명 4 보존 검증.
- **검증 단위:** 스키마 오류(필드 누락·additionalProperties·enum·길이·배열 개수·hook/cta 누락), 게이트 오류(id 불연속/중복, sourceRef 범위 초과, 존재하지 않는 scene 참조, product.name 불일치), 경고 케이스(mediaHint 초과, 알 수 없는 layout 미지원, tension 없음 허용, aiSummary 비트 불일치).
- **회귀:** 기존 `PickImportServiceTests`(있다면)와 ImportView/AppModel 테스트, 기존 프로젝트 디코딩 하위 호환.
- **수동 체크:** A2·A3·A9 UI 흐름, 가져온 10씬 프로젝트로 대본 편집·미리보기·TTS·Export 1회 확인.

---

## 8. 구현 시 주의·미결 정리

1. **파일명 불일치:** GadgetCut PLAN의 `plan_review.md` vs 채택본의 `plan_check.md` → 둘 다 허용하거나 `plan_check.md`를 기본으로.
2. **`Scene` 필드 vs 메타 sidecar:** `beat`·`sourceRef`·`visual`은 보존 목적이므로 어느 한 곳에만 두고 렌더 경로에서 읽지 않는다. `VariantSet`은 기존 `variants.hooks`/`variants.ctas`를 그대로 쓰고 별도 `ctaVariants` 필드를 중복 생성하지 않는다.
3. **상대 경로:** `product.pickRef` 상대 경로는 `shorts_plan.json`이 있는 폴더 기준. Pick JSON을 못 찾으면 파일 선택 요청.
4. **미지원 layout:** `SceneLayout`에 없는 값은 스키마가 enum으로 막으므로 정상 계획에서는 발생하지 않는다. 스키마 버전이 올라가 새 layout이 생긴 경우를 대비해 디코딩 시 미지 값은 기본 레이아웃+경고로 폴백하면 된다.
5. **숫자 규칙(R6) 모델명 예외:** `Ryzen 7 H 255`, `Wi-Fi 6E`, `블루투스 5.2` 같은 모델명·규격명 숫자는 숫자 1개 규칙에서 제외한다. 경고 구현 시 이름 내부 숫자를 분리 카운트하지 않도록 주의.
6. **기본값 유지:** `shorts_plan.json`은 렌더·TTS·자막·BGM을 담지 않는다. 가져오기는 이 설정들을 바꾸지 않는다.
7. **의존성 금지:** JSON Schema 검증 라이브러리를 새로 번들하지 않는다. Swift `Codable` + 수동 검증으로 구현하고, 픽스처 테스트로 스키마 규칙을 고정한다.

---

## 9. 참고 문서 요약

- **역할·워크플로:** `shorts_studio_gadgetcut.md` v2.1 §5(`shorts_plan` 계약)·§8(파일럿 절차·수락 기준).
- **파일럿 진행·수동 절차·브리지 6항목:** `pilot/PILOT.md`(§2 수동 매핑표, §3 검수, §6 GadgetCut 지원 요구사항).
- **`gadgetcut_plan` 생성 규칙·게이트 원문:** `gadgetcut_plan.md` v0.2.
- **GadgetCut 내부 승인안:** `/Users/lee/Documents/Apps/GadgetCut-07/docs/plans/PLAN_gadgetcut_plan_shorts_plan_import.md` v1.0(옵션 B — 최소 브리지 + Pick JSON 옆 자동 감지).
- **GadgetCut 가져오기 정본:** `/Users/lee/Documents/Apps/GadgetCut-07/docs/IMPORT.md`.
