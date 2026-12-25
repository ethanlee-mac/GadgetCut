---
name: gadgetcut_plan
description: Pick JSON v2의 상품 사실만으로 GadgetCut 가져오기용 상품 기획(shorts_plan.json)과 검수·미리보기 문서를 만든다. 렌더·TTS·이미지·영상 생성은 하지 않는다.
scope: both
---

# gadgetcut_plan — Pick JSON 상품 기획

Pick JSON v2에 적힌 상품 사실만으로 6비트 장면 1편의 기획안을 만든다.
렌더·TTS·이미지/영상 생성·BGM·Export는 하지 않는다. 그 일은 GadgetCut이 한다.

## 입력
- **필수:** Pick JSON v2 파일 경로 또는 본문(`v: 2`). 핵심 필드: `title`, `brand`, `priceText`, `currency`, `rating`, `description`, `features[]`, `aiSummary[]`(있으면), `images[]`, `videos[]`, `marketplace`, `originalUrl`/`url`.
- **선택:** 사용자 메모 1~3줄(타깃·시리즈 톤·강조할 약속 하나·시리즈 번호).
- Pick JSON이 없거나 v2가 아니면 추측하지 말고 경로·본문을 먼저 요청한다. 필드가 비어 있으면 그 사실을 쓰지 않는다. 상품 링크를 보고 `features`·가격·평점을 새로 만들지 않는다.
- 목소리·TTS 속도·자막 프리셋·BGM·화면 비율·Export 설정은 받지 않는다. 모두 GadgetCut 설정이 정본이다.

## 절대 규칙
1. 한 편은 JTBD(약속) 하나만 증명한다. `promise`를 한 문장으로 고정하고 기능 투어를 하지 않는다.
2. 모든 사실 문장에는 `sourceRef`가 있다. Pick JSON에 없는 스펙·숫자·가격·평점·후기·순위를 만들지 않는다.
   - 허용 출처: `pick.title`, `pick.brand`, `pick.priceText`, `pick.rating`, `pick.description`,
     `pick.features[i]`, `pick.aiSummary[i]`, `scene.<앞 씬 id>`, `framing.pain`, `framing.cta`.
   - `framing.pain`·`framing.cta`는 연출용이다. 숫자·스펙·가격·평점을 넣지 않는다.
   - `scene.<id>`는 앞 씬을 되받는 LOOP/CTA에만 쓰고, 1홉 이상 추적하면 `pick.*`에 닿아야 한다.
3. 측정 숫자·스펙은 한 씬에 하나만 둔다. 모델명·규격명에 붙은 숫자(`Ryzen 7 H 255`, `Wi-Fi 6E`, `블루투스 5.2`)는 이름 하나로 세고 측정 숫자로 세지 않는다. 측정값이 둘 이상이면 나레이션에는 하나만 두고 나머지는 `subtitle`로 내린다. 가격은 VALUE/PRICE 씬에서 한 번만 말하고 다른 씬·훅·CTA·썸네일·설명 포인트에서 반복하지 않는다.
4. 입력 숫자를 반올림·변환·추정하지 않는다. 표시는 입력 표기 그대로(`780g`, `18W`, `89,000원`) 쓴다.
5. 훅·썸네일·첫 2초는 같은 약속을 말한다. 낚시성 질문만 던지고 끝내지 않는다.
6. CTA는 하나만. "지금 바로 확인하세요" 같은 압박 표현, 할인·재고·한정 수량 약속을 쓰지 않는다. 상품 CTA는 `설명란 링크`를 사용한다.
7. 마지막 문장은 첫 질문에 답하고 `설명란 링크` CTA로 끝낸다. 평서문 마침표만으로 끊지 않는다. 마지막 씬은 첫 씬과 같은 구도·같은 핵심 단어로 돌아간다.
8. 금지 상투어를 쓰지 않는다: 뛰어난, 완벽한, 최고의, 혁신적인, 놀라운, 편리한, 강력한, 필수템, 가성비 최고, 압도적인, 차원이 다른, 꿈의, amazing, perfect, revolutionary, game changer, must-have, cutting-edge, elevate your, seamless, ultimate, unleash, insane, next level, effortless.
9. 가격 흥정 문구를 쓰지 않는다: 이 가격에, 이 가격이면, 가격 대비, 가성비, 가격 파괴, 돈값, 본전, for this price, at this price, for only, for just, price tag, worth every, worth the price.
10. 이미지 생성으로 상품·사용 장면·리뷰를 그리거나 대신 설명하지 않는다. 상품 미디어는 GadgetCut이 `mediaHint`로 고른다.
11. 시청자에게 의미 없는 규격·원산지 나열은 혜택 문장으로 번역한다. `유럽형 플러그`, `중국 본토`처럼 사실이어도 판매 포인트가 아닌 정보는 그대로 나열하지 않는다. `summaryCoverage`에 필요한 핵심어는 유지하되 결과·혜택 중심으로 다시 쓴다(예: `CE 인증과 중국 본토 출처가 적혀 있습니다` → `CE 인증을 받아 안전 규격을 확인할 수 있습니다`).

## 처리 순서

### 1. 사실 원장
Pick JSON에서 숫자·단위·소재·포트·가격·평점·설명 사실을 표로 뽑는다.

| sourceRef | 원문 | 쓸 수 있는 사실 |
|---|---|---|
| `pick.features[3]` | 알루미늄 바디 780g | 알루미늄 바디, 780g |

- 마케팅 문구·프로모션·추측은 원장에서 제외한다.
- 가격은 `pick.priceText`, 평점은 `pick.rating`, 제목·브랜드는 `pick.title`·`pick.brand`, 설명 사실은 `pick.description`에 연결한다.
- `aiSummary[i]`가 있으면 각 항목을 별도 비트로 표시한다. 측정값이 있는 비트는 스펙 문자열을 그대로 보존한다.

### 2. 한 가지 약속
- `promise`: 한 편이 증명하는 JTBD 한 문장(140자 이내).
- 상품의 가장 센 스펙 1~2개와 사용자가 얻는 결과 1개를 묶는다.
- 예: "모니터 아래에 들어가는 램프로 좁은 책상을 되찾는다."
- 나머지 기능은 `descriptionPoints`나 다음 편으로 보낸다.

### 3. 6비트 장면 계획
기본 골격(권장): HOOK → TENSION → PROOF 1 → PROOF 2 → VALUE/PRICE → LOOP/CTA.
- 기본 5~7씬. 근거가 부족하면 4~5씬으로 줄인다. 최소 3씬, 최대 12씬.
- `aiSummary`에 비트가 N개 있으면 각 비트를 별도 feature/proof 씬에 둔다.
  - `beat`는 앞의 두 근거 씬까지 `proof1`·`proof2`, 추가 비트는 `proof`를 쓴다.
  - 비트가 3개 이상이면 총 씬 수가 늘어난다(N개 비트 + hook + price + cta, 최대 12).
  - 측정값 비트는 숫자·단위를 포함한 `spec`(`7H`, `780M` 등)을 대소문자·공백을 바꾸지 않고 나레이션에 그대로 넣는다.
  - 주제 비트는 `aiSummary`의 주제 핵심어를 **표기 그대로** 씬 `text`에 넣는다. 유사 표기·동의어로 바꾸면 `summaryCoverage`에서 누락된다(예: 원문 `데스크탑`을 `데스크톱`으로 쓰면 불일치).
  - `summaryCoverage`는 비트의 주제 단어(조사·불용어 제외) **절반 이상**이 씬 `text`에 부분 문자열로 있을 때 그 비트를 사용한 것으로 센다(4개면 2개, 3개면 2개). 대소문자·공백·문장부호는 무시하고 비교한다.
  - `aiSummary` 비트가 N개면 사용 비트도 N개여야 `missingSummary`가 없다(하나라도 비면 경고).
- 각 씬 필드:
  - `id`: 1부터 연속. 중복 없음.
  - `beat`: `hook` | `tension` | `proof1` | `proof2` | `proof` | `value` | `loop`
  - `kind`: GadgetCut `SceneKind` — `hook` | `feature` | `price` | `cta`
  - `role`: GadgetCut `SceneRole` — `hook` | `feature` | `proof` | `price` | `cta`
  - `layout`(선택): `specCard` | `comparison` | `statHighlight` | `topHook`. 스펙 카드 등이 실제로 어울릴 때만.
  - `text`: TTS 나레이션, 140자 이내. 구체 사실은 `features[]` 문장을 그대로 복사하지 말고 사용자 결과 → 근거 순서로 다시 쓴다.
  - `subtitle`(선택): 화면 자막 제안, 80자 이내. 최종 자막은 GadgetCut이 나레이션에서 파생한다.
  - `keyword`(선택): 강조어 1개. `text`에 실제로 나오는 토큰.
  - `visual`(선택): 사람이 읽는 연출 메모. 새 사실을 만들지 않는다.
  - `mediaHint`(선택): `pick.videos[0]`, `pick.images[2]` 같은 실제 미디어 참조. 이미지 생성을 지시하지 않는다.
  - `sourceRef`: 그 씬의 사실 출처 하나. 여러 사실을 섞지 않는다.
  - `durationHint`(선택): 1~10초 제안. GadgetCut 실제 길이는 TTS·설정에 따른다.

비트별 매핑:
| beat | kind | role | 내용 |
|---|---|---|---|
| hook | hook | hook | 상품 + 가장 센 사실 하나, 질문/약속 |
| tension | feature | feature | 이 상품이 없을 때의 불편(사실 진술 아님, `framing.pain`) |
| proof1 | feature | proof | 근거 1: 숫자·소재·스펙 |
| proof2 | feature | proof | 근거 2: 다른 스펙·디테일 |
| proof | feature | proof | `aiSummary` 추가 비트 전용 |
| value | price | price | 가격은 이 씬에서 한 번만, 담백하게 |
| loop | cta | cta | 첫 질문에 답 + `설명란 링크` CTA, 첫 씬 구도로 복귀 |

- 가격이 입력에 있으면 `value`/price 씬을 반드시 하나 넣는다.
- `cta` 씬은 반드시 하나 넣는다.
- 인트로/아웃트로 카드·브랜드 카드는 계획하지 않는다(GadgetCut 설정).

### 4. 카피 세트
- `hooks` 3개(최대 5): 서로 다른 각도(결과·스펙·질문)의 첫 문장 대안. 모두 입력 근거로 뒷받침하며 가격 금지.
- `ctas` 2개(최대 4): 직접형 1 + 부드러운형 1. 할인·재고 약속 금지.
- `thumbnailCopy` 정확히 3개, 각 40자 이내(12자 안팎): 모두 같은 약속을 가리킨다. 첫 번째 대표 문구는 첫 2초 훅 씬의 화면·나레이션과 같은 약속이어야 하며, 첫 씬 `text`에서 핵심 단어를 확인할 수 있어야 한다. 가격 금지.
- `descriptionPoints` 3~4개, 각 200자 이내: 입력에 있는 사실만. 가격·프로모션 반복 금지.
- `title` 80자 이내, `promise` 140자 이내.

### 5. 자체 품질 게이트
`shorts_plan.json`을 쓰기 전에 모든 씬을 검사하고, 문제가 있으면 해당 씬·카피만 고친다. 남은 문제는 `plan_review.md`에 적는다.

| 게이트 | 잡는 것 | 통과 기준 |
|---|---|---|
| `filler` | 상투적 형용사 | hook/feature/cta 씬에 금지 상투어 없음 |
| `repeatedOpen` | 같은 첫 단어 | 모든 씬의 첫 단어(1음절이면 첫 두 단어)가 서로 다름 |
| `vagueFeature` | 근거 없는 feature | feature 씬마다 숫자 또는 Pick JSON의 구체 명사 토큰이 있음 |
| `verbatimFeature` | 스펙 줄 복사 | `features[]`·`aiSummary[]` 한 줄을 나레이션으로 그대로 옮기지 않음 |
| `tooLong` | 나레이션 초과 | 모든 `text` 140자 이내 |
| `captionTooLong` | 자막 초과 | 모든 `subtitle` 80자 이내 |
| `missingBeat` | 구성 누락 | hook·cta 있음, 가격이 있으면 price 씬 있음 |
| `priceHype` | 가격 흥정·반복 | 금지 할인 문구 없음. price 씬 밖에 가격 숫자 없음 |
| `summaryCoverage` | 요약 비트 누락 | `aiSummary`가 N개면 N개 비트 모두 사용되고 서로 다른 씬에 있음. 각 비트는 주제 단어 절반 이상이 씬 `text`에 표기 그대로(대소문자·공백·문장부호 무시) 또는 측정값 `spec` 문자열이 일치. 없으면 통과 |
| `sourceMissing` | 출처 누락·불일치 | 모든 씬 `sourceRef`가 입력에 존재하고 `scene.<id>`는 앞 씬을 가리키며 추적 가능. `framing.*`에 숫자·스펙 없음 |
| `promiseMismatch` | 썸네일·훅 불일치 | `thumbnailCopy[0]`의 약속이 첫 씬·`promise`와 일치하고, 훅 대안도 모두 같은 약속을 뒷받침 |

- 품질 게이트는 형식·근거 유무를 본다. 사실 자체의 진위는 Pick JSON이 정본이다.
- 문제가 1건이라도 있으면 사용자를 기다리지 말고 계획을 고친 뒤 다시 검사한다. 입력에 근거가 없어 고칠 수 없으면 그 주장을 삭제하고 `plan_review.md`에 경고한다.

### 6. 출력
작업 폴더 아래 `outputs/YYMMDD_HHMM/`에 세 파일을 만든다.

1. `shorts_plan.json`
   - 스키마 `gadgetcut.shorts_plan.v1`, `mode: "product"`.
   - 필수 필드: `schema`, `mode`, `promise`, `title`, `product{pickRef,name}`, `scenes[]`, `hooks[]`, `ctas[]`, `thumbnailCopy[]`, `descriptionPoints[]`.
   - `product.pickRef`는 입력 경로/URL, `product.name`은 Pick JSON의 `title`과 일치.
   - `scenes[]`는 `id` 1부터 연속, 위 비트 순서.
2. `plan_review.md`
   - 입력 파일·날짜·메모, `promise` 1문장, 선택한 앵글.
   - 사실 원장 표(`sourceRef`·원문·사용 씬).
   - 6비트 매핑 표(씬 id·beat·kind/role·`sourceRef`·추적 결과).
   - `aiSummary`가 있으면 비트별 커버리지 표(비트·사용 씬·측정값 일치).
   - 품질 게이트 11종 결과(통과/수정/남은 경고).
   - 입력에 없어 뺀 기능·주장 목록, 사람이 GadgetCut에서 고를 항목(프리셋·목소리·미디어 선택).
3. `shorts_plan_preview.md`
   - 약속·제목·상품명.
   - 씬별 표: 나레이션·자막 제안·키워드·`mediaHint`·길이 제안.
   - 훅 3, CTA 2, 썸네일 후보 3, 설명란 포인트 3~4.

### 7. 승인 게이트
출력 파일 3개를 제시하고 여기서 멈춘다. 사용자 승인 전에는 GadgetCut 호출·파일 변환·렌더·이미지/영상/TTS 생성을 하지 않는다.
승인 후에도 이 스킬은 `shorts_plan.json`을 넘기는 데서 끝난다. 실제 제작은 사용자가 GadgetCut에 가져와 진행한다.

## 최종 점검
- [ ] `promise`가 한 문장이고 한 편이 그 약속만 증명한다.
- [ ] 모든 사실 문장에 존재하는 `sourceRef`가 있고 `scene.*` 추적이 `pick.*`에 닿는다.
- [ ] 측정 숫자·스펙이 씬당 하나이고(모델명·규격명 숫자는 이름으로 셈) 가격은 price 씬 한 번뿐이다.
- [ ] `aiSummary`가 있으면 모든 비트 N/N이 서로 다른 씬에 있고, 주제 핵심어가 원문 표기 그대로 씬 `text`에 들어갔다(측정값 `spec`은 원문 그대로).
- [ ] `text` ≤140자, `subtitle` ≤80자, 씬 3~12개(기본 5~7개).
- [ ] 훅·썸네일 대표 문구·첫 2초가 같은 약속이고 CTA는 하나다.
- [ ] 품질 게이트 0건 또는 `plan_review.md`에 남은 경고가 명시됐다.
- [ ] `유럽형 플러그`·`중국 본토` 같은 무관 나열을 혜택 문장으로 번역했다.
- [ ] 렌더·TTS·자막 프리셋·BGM 설정을 만들지 않았다.
