# plan_check — GMKtec K12 `shorts_plan.json` 판정

> 대상: `/Users/lee/Downloads/GMKtec K12/shorts_plan.json` (`gadgetcut_plan` 산출물, 2026-12-19)
> 기준: `shorts_plan.schema.json` · GadgetCut `ScriptService.ScriptQuality` · `gadgetcut_plan.md`
> 검증: `jsonschema 4.26.0` + `ScriptQuality` 9종·`summaryBeats`/`summaryCoverage` Python 재현

**변경 1줄:** `gadgetcut_plan` 산출물을 계약·게이트·기획 규칙에 대조해 **조건부 통과**로 판정하고, 고칠 곳을 **게이트 1 + 품질 2 + 규칙 1**로 확정했다.

**영향:**
- **참조 지점:** `shorts_plan.schema.json`(계약) / `GadgetCut/Services/ScriptService.swift` `summaryCoverage`(1053~1089)·`matchesTopic`(1136~1145) / `GadgetCut/Services/NarrationText.swift` `summaryBeats`·`phraseTopic`·`specToken` / `gadgetcut_plan.md`(6비트 골격·숫자 1개) / `pilot/PILOT.md`(수동 입력 매핑)
- **규칙·수치 정본 위치:** 씬 3~12개, `text`≤140자, `subtitle`≤80자, `durationHint` 1~10초, aiSummary 비트마다 별도 씬(`sceneSpread ≥ beats.count`), 가격은 price 씬 1회, 훅 첫 토큰 중복 금지
- **예외 조항:** `tension`은 스키마 강제가 아니다(기본 골격의 권장 비트). `thumbnailCopy`는 씬 `text`와 문자 그대로 일치할 필요가 없다. 모델명·규격명에 붙은 숫자(`Ryzen 7 H 255`, `Wi-Fi 6E`)는 "씬당 숫자 1개" 규칙에 예외를 명시해야 한다.

**[NEXT]** 씬 7 한 줄을 고쳐 `summaryCoverage` 7/7을 통과시킨 뒤, GadgetCut에 수동 입력한다(`pilot/PILOT.md` 매핑표).

## 1. 판정 요약

| 검사 | 결과 |
|---|---|
| JSON Schema (`jsonschema`) | **통과** — 0건 |
| ScriptQuality 9종 | **1건** — `missingSummary`(씬 0) |
| `gadgetcut_plan` 기획 규칙 | 위반 2건(씬 2·4 숫자) + 권장 1건(`tension` 없음) |
| 길이·수량 | 통과 — `text` 최대 52자, `subtitle` 최대 26자, `durationHint` 합 37초 |

**결론: 구조는 정상이고, GadgetCut 게이트에서 `summaryCoverage` 1건만 걸린다. 씬 7 한 줄만 고치면 게이트는 깨끗해진다.**

## 2. 통과한 것

- 필수 10필드, `additionalProperties:false`, 씬 10개(3~12), `id` 1~10 연속
- `beat`/`kind`/`role`/`layout` enum 및 beat→kind·role 조건 전부 일치
- `hooks` 3, `ctas` 2, `thumbnailCopy` 3(≤40자), `descriptionPoints` 4(≤200자)
- `bannedFillers` 0, `bannedDealPhrases` 0, `priceDigits`(298·61) 비가격 씬 0
- `repeatedOpen` 0(10씬 첫 토큰 모두 상이), `verbatimFeature` 0, `vagueFeature` 0
- price 씬 1개·cta 씬 1개(`missingBeat` 0), `sourceRef` 전부 정규식 일치
- `aiSummary` 비트 7개 중 6개가 각각 다른 씬에 반영(씬 2~8)

## 3. 고칠 것

### 3-1. [게이트] 씬 7 — `summaryCoverage` 6/7 (필수)

| beat | 추출 결과 | 매칭 씬 |
|---|---|---|
| 0 | spec `7H` | 2 |
| 1 | topic `내장형 라데온 780M 그래픽 카드` | 3 |
| 2 | topic `Wi-Fi 6E 및 블루투스 5.2` | 4 |
| 3 | topic `USB-C 포트 및 유럽형 플러그` | 5 |
| 4 | topic `베어본 구성, 메모리 및 저장장치` | 6 |
| 5 | topic `컴팩트한 미니 데스크탑 디자인` | **없음** |
| 6 | topic `CE 인증 및 중국 본토` | 8 |

- 원인: `aiSummary[5]`는 **데스크탑**(탑), 씬 7은 **데스크톱**(톱)이라 `normalize` 후 부분 문자열이 맞지 않는다. 주제 단어 4개(`컴팩트한`·`미니`·`데스크탑`·`디자인`) 중 `미니` 1개만 맞아 필요치 2개에 못 미친다.
- 수정(씬 7 `text`):
  - 전: `형태는 미니 데스크톱이라 사무실이나 홈 오피스 책상에 놓기 좋습니다.`
  - 후: `형태는 컴팩트한 미니 데스크탑이라 사무실이나 홈 오피스 책상에 놓기 좋습니다.`
  - 결과: `컴팩트한`·`미니`·`데스크탑` 3/4 매칭 → `used=7/7`, `sceneSpread=7/7`.

### 3-2. [품질] 씬 5 — 한국 시청자와 무관한 `유럽형 플러그` (권장)

- 현행: `포트 쪽은 USB-C가 있고, 전원은 유럽형 플러그 구성입니다.`
- 문제: 한국 판매·시청 맥락에서 의미가 없고, 플러그 규격을 판매 장점으로 오해하게 만든다.
- 수정(씬 5 `text` / `subtitle`):
  - `포트 쪽은 USB-C가 있어 최신 기기를 바로 잇습니다.`
  - subtitle: `USB-C 포트`
- 커버리지 유지: 주제 단어 `usb`·`c`·`포트`·`유럽형` 중 3개 매칭 → 통과.

### 3-3. [품질] 씬 8 — 혜택이 아닌 인증·원산지 나열 (권장)

- 현행: `인증 정보로는 CE 인증과 중국 본토 출처가 적혀 있습니다.`
- 문제: "적혀 있습니다"는 정보 나열이고, 중국 본토 출처는 쇼츠 판매 포인트가 아니다.
- 수정(씬 8 `text` / `subtitle`):
  - `CE 인증을 받아 안전 규격을 확인할 수 있습니다.`
  - subtitle: `CE 인증`
- 커버리지 유지: 주제 단어 4개 중 `ce`·`인증` 2개 매칭 → 통과.

### 3-4. [규칙] "씬당 숫자 1개"와 모델명 (문서 보완)

- 현행 위반: 씬 2 `Ryzen 7 H 255, 최대 4.9GHz` → 숫자 3개(`7`,`255`,`4.9`), 씬 4 `Wi-Fi 6E와 블루투스 5.2` → 숫자 2개(`6`,`5.2`).
- `Ryzen 7 H 255`·`Wi-Fi 6E`는 제품명·규격명이라 숫자를 뺄 수 없다. 규칙에 **"모델명·규격명은 하나의 이름으로 센다"** 예외를 넣는 것이 맞다.
- 그 위에서 측정 스펙을 하나만 말하도록 다듬으면:
  - 씬 2 `text`: `프로세서는 AMD Ryzen 7 H 255로 멀티미디어 작업을 처리합니다.` (subtitle `Ryzen 7 H 255 · 4.9GHz` 유지)
  - 씬 4 `text`: `무선 연결은 Wi-Fi 6E와 블루투스를 지원해 기기를 잇습니다.` (subtitle `Wi-Fi 6E · 블루투스 5.2` 유지)
- 두 씬 모두 커버리지 유지(`7H` 매칭, 주제 단어 `wi`·`fi`·`6e`·`블루투스` 4/4). `ScriptQuality`는 숫자 개수를 세지 않으므로 게이트 영향은 없다.

### 3-5. [선택] `tension` 비트 없음

- 스키마·게이트 강제 아님. 다만 `gadgetcut_plan.md` 기본 골격의 `tension`이 비어 있다.
- 씬 6(`다만 베어본 구성이라…`)이 이미 단점을 짚으므로 `beat`를 `proof` → `tension`으로 바꾸면 선언상 골격이 채워진다. 함께 `role`을 `proof` → `feature`로 바꿔야 스키마 조건을 만족한다.

### 3-6. 참고

- `thumbnailCopy[0]` `책상 위 미니 PC`는 훅 문장에 그대로 없지만 규칙 위반은 아니다(썸네일 문구는 별도 필드).
- `durationHint` 합 37초는 계획값이며, 실제 길이는 GadgetCut TTS가 정한다.

## 4. 다음 순서

1. 위 3-1(필수) + 3-2·3-3(권장)을 반영한다. 3-4는 `gadgetcut_plan.md` 예외 조항 추가와 함께 처리한다.
2. 수정본으로 `ScriptQuality`를 다시 돌려 `issues` 0건을 확인한다.
3. GadgetCut에 수동 입력한다 — `pilot/PILOT.md` 매핑표대로 10씬(`kind`/`role`/`layout`/`text`/`subtitle`/`keyword`/`mediaHint`), 훅 3·CTA 2·썸네일 3·설명 포인트 4 반영, 9:16 1080×1920 30fps, `price-punch` 프리셋으로 TTS→Export.
