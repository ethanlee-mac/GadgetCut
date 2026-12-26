# SCRIPT — 대본 생성과 품질 게이트

> 대상: `GadgetCut/Services/ScriptService.swift`, `GadgetCut/Resources/prompts/*.md`
> 관련: `docs/IMPORT.md`(Pick JSON 입력), `docs/CHANGELOG.md`

## 1. 생성 흐름

1. **입력 정리** — Pick JSON에서 `title`, `price`, `marketplace`, `features`, `description`, `aiSummary`, `rating`, 미디어 개수를 JSON으로 묶어 LLM에 보낸다. 대본은 **`aiSummary`의 사실 불릿 → `description` → `features` 순서**로 근거를 고른다. 마케팅 문구·가격·프로모션은 재료에서 제외한다. 값이 비어 있으면 그 장면에서 그 사실을 언급하지 않는다. `aiSummary`의 사실 불릿은(숫자+단위 측정 불릿 우선, 최대 8개) `beats[]`(spec/topic/line)로 미리 뽑아 프롬프트에 넣고, 생성 후 `summaryCoverage`로 `min(3, 비트 수)`개 스펙이 실제 대본에 나왔는지 검사한다. 미달이면 1회 repair를 요청하며, 이 게이트는 사용자에게 보이는 실패가 아니라 조용한 재시도다.
2. **프리셋 프롬프트** — `price-punch`(가격충격형, 기본), `informative`(클린테크), `short-punch`(짧은 펀치). 각 md 파일이 시스템 프롬프트의 정본이고, 앱이 언어 지시·품질 기준·variant 필드 지시를 뒤에 붙인다.
3. **출력 계약** — `title`, `hook`, `scenes[kind/text/visual/keyword/role]`, `hookVariants`(3개), `ctaVariants`(2개). `kind`는 hook·feature·price·cta 중 하나이고 최소 hook 1개가 필수다.
4. **결정론 검증** — JSON 파싱, 장면 3~12개, 빈 문장 금지, hook 존재, variant 정리(대본 140자·중복 제거).
5. **품질 게이트** — 아래 규칙으로 문제 장면을 찾는다. 문제가 있으면 **전체 재생성이 아니라 문제 장면만 고치는 교정 요청을 1회** 보낸다. 교정 후에도 남으면 로그에 경고만 남기고 대본을 사용한다(무한 재시도 금지).
6. **로컬 폴백** — API 키가 없거나 2회 요청이 실패하면 `NarrationText.lines(features:description:limit:)`로 최대 4줄을 만든다. 문법은 단순하지만 네트워크 없이 항상 동작한다.

## 2. 품질 게이트 규칙

| 규칙 | 잡는 것 | 판정 |
| --- | --- | --- |
| `filler` | 상투적 형용사 | hook·feature·cta에 `뛰어난`, `완벽한`, `amazing`, `game changer` 등 금지어 |
| `repeatedOpen` | 같은 첫 단어 | 앞 장면과 첫 단어(또는 첫 두 단어)가 같음 |
| `vagueFeature` | 근거 없는 feature | 숫자도 없고 `features`·`description`·가격의 고유 토큰과 겹치지 않음 |
| `verbatimFeature` | 스펙 줄 복사 | `features[]` 한 줄을 그대로 옮김 |
| `tooLong` | 대본 초과 | 140자 초과(한 호흡 말하기 기준) |
| `captionTooLong` | 자막 초과 | 80자 초과(화면 1~2줄 기준) |
| `missingBeat` | 구성 누락 | 가격이 있는데 price 장면 없음, cta 장면 없음 |
| `priceHype` | 가격 흥정 늬앙스 | `이 가격에`, `가격 대비`, `가성비`, `for this price` 같은 딜 프레이밍, 또는 price 장면 밖에서 가격 숫자 반복 |

**가격은 사실이지 세일즈 포인트가 아니다.** price 장면에서 한 번만 담백하게 말하고, hook·feature·cta에서는 가격을 다시 꺼내지 않는다. "이 가격에 이만한 제품 없죠" 같은 문장은 `priceHype`으로 잡는다.

### 대본과 자막은 별개다

| 용도 | 필드 | 예산 | 규칙 |
| --- | --- | --- | --- |
| TTS·음성 미리보기 | `Scene.text` | 140자 | 자연스러운 1~2문장. 조사·연결어 생략 금지 |
| 화면 캡션·SRT·번인 자막 | `Scene.subtitle` | 80자 | 대본에서 파생한 앞부분. 절 경계에서 자름 |

- LLM은 **대본만** 쓴다. 자막은 항상 로컬에서 결정적으로 파생하므로 API 비용·실패 지점이 늘지 않는다.
- 사용자가 대본을 고치면 자막을 다시 파생하고, 자막만 따로 고칠 수도 있다(`AppModel.updateSceneSubtitle`).
- 파생 규칙 정본은 `NarrationText.caption(for:limit:)`다. 숫자와 단위는 절대 분리하지 않는다(`350니트`).
- 구 프로젝트 파일은 `subtitle`이 없어 `nil`이고, 그때는 대본을 그대로 자막으로 쓴다.

게이트는 **형식과 근거 유무**를 본다. 사실 관계(스펙이 실제로 맞는지)는 검사하지 않으므로, 입력 JSON의 `features`·`description`이 부실하면 대본도 부실해진다.

## 3. 대본 품질이 떨어질 때 확인 순서

1. **입력**: `features`가 "뛰어난 성능" 같은 마케팅 문구만 있는지, `description`이 비어 있는지 확인한다. 숫자·재질·포트·크기·평점이 들어가야 대본에 쓸 재료가 생긴다.
2. **모델**: 설정 > 대본의 모델이 `glm-5.3-flash` 같은 소형 모델이면 구체성이 떨어지기 쉽다. 상위 모델로 바꿔 같은 JSON을 다시 생성해 비교한다.
3. **프리셋**: 가격 강조가 필요하면 `price-punch`, 스펙 설명이 중심이면 `informative`가 맞다.
4. **로그**: `Script` 카테고리 로그에서 `quality gate · N issue(s)`와 장면별 사유를 확인한다. 교정 후에도 `quality issues remain`이 뜨면 모델을 바꾸는 편이 빠르다.
5. **언어**: 앱 언어와 대본 언어가 다르면 설정 > 일반의 언어를 먼저 맞춘다.

## 4. 비용

- 정상 1회, 품질 게이트 발동 시 최대 2회 요청이다.
- 교정 요청에는 상품 입력과 거절된 대본, 문제 목록이 함께 들어가므로 두 번째 요청의 입력 토큰이 첫 요청보다 크다.
- 실패 재시도(네트워크 오류·형식 오류)도 최대 2회 시도이며, 타임아웃·취소한 요청은 재시도하지 않는다. 요청 타임아웃은 120초(리소스 240초)다.
