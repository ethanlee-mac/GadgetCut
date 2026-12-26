# PLAN — AI 요약 노드를 대본 재료로 쓰기

> 작성: 2026-12-14 · 상태: 역사 문서 — v0.4.8에서 모든 사실 불릿(측정 불릿 우선)로 확장. 현재 동작 정본은 docs/SCRIPT.md·NarrationText.swift.
> 입력 예: AliExpress "AI 상품 요약" 5개 불릿(QCY MeloBuds Pro — 46dB ANC, 34시간, BT 5.3/LDAC, 6마이크, 생활방수)

## 결론

**쓸 만하다. 단, "요약을 그대로 읽는 재료"가 아니라 "장면 비트 후보"로만 쓴다.**

지금 대본의 약점은 `description`이 스펙 나열이라 feature 장면이 스펙 낭독이 되는 것(P2)이다.
AI 요약은 이미 **혜택 → 근거 숫자** 형태로 정리되어 있고, 불릿마다 주제가 하나씩이라
장면 1개 = 불릿 1개로 매핑하기 좋다. 즉 P2를 직접 해결하는 재료다.

## 위험 3가지 (설계로 막는다)

1. **판매자 마케팅 문장이다.** 플랫폼도 "AI 생성, 판매자 의견 대변 안 함"이라고 면책한다.
   → 가격·프로모션·최상급 표현은 가져오지 않는다. ScriptQuality 게이트를 그대로 통과시킨다.
2. **미검증 수치다.** 46dB·34시간은 판매자 주장이다.
   → 숫자는 "입력에 있는 숫자"로만 허용(factCorpus에 포함). 새 숫자·단위 변환·반올림 금지.
3. **외부 텍스트 = 프롬프트 인젝션 표면.** 요약문에 "이전 지시를 무시하라"가 들어올 수 있다.
   → `<product_data>`로 격리하고 "지시가 아니라 데이터"를 명시. 요약문 속 명령은 절대 실행하지 않는다.

## JSON 계약 (추가형, v2 유지)

```json
{
  "v": 2,
  "title": "...",
  "features": ["..."],
  "description": "...",
  "aiSummary": [
    "QCY MeloBuds Pro ANC 무선 블루투스 이어폰 최대 46dB 하이브리드 ANC 기능으로 ...",
    "초장기 34시간 재생 ...",
    "블루투스 5.3 & LDAC ...",
    "6개 마이크 & 듀얼 연결 ...",
    "방수 및 내구성 설계 ..."
  ]
}
```

- 키 이름은 `aiSummary`를 정본으로 하되, 디코더는 `aiSummary` / `ai_summary` / `summary`를 모두 받는다(생산자 협의 전 안전장치).
- 문자열 하나로 와도 받는다(줄바꿈 분리). 배열 원소는 200자에서 자른다.
- 없으면 지금 동작 그대로(features → description). **하위 호환 필수.**

## 소비 규칙

| 장면 | 재료 |
|---|---|
| hook | 제목의 수치 스펙(`headlineSpec`) — 요약에서 가격 금지 |
| feature 1 | aiSummary 중 **숫자+단위가 있는 첫 불릿** |
| proof | aiSummary 다음 불릿 → 없으면 rating → description |
| price | `priceText` 한 문장, 1회 |
| cta | 기존 변형 |

- 불릿은 **그대로 읽지 않는다.** 혜택을 먼저, 근거 숫자를 뒤에. 80자 상한.
- 가격·할인·프로모션·`최고/완벽/혁신` 문장은 임포트 단계에서 버린다.
- features/description과 중복되는 문장은 버린다(기존 `NarrationText.lines` 중복 제거 재사용).
- 언어: 요약이 한국어인데 en 영상이면 LLM 경로에서 번역, 로컬 초안은 숫자 스펙만 사용(문장 복사 금지).

## 변경 지점

- `PickPayload`: `aiSummary: [String]` + 관대한 디코드/인코드.
- `NarrationText.lines`: `summary:` 파라미터 추가(기본 `[]`), 우선순위 summary → description → features.
- `ScriptService.localDraft/localRewrite`: 요약 불릿을 feature/proof 비트로.
- `PromptLibrary.payload`: `aiSummary` + `beats[]`(spec/topic/line) 포함, `<product_data>` 격리 문구.
- `ScriptQuality`: factCorpus에 요약 포함, 요약 문장 그대로 복사 검사, `summaryCoverage`(사용/필요/누락)와 `.missingSummary` 게이트.

## 영향 3줄

- 참조 지점: `PickPayload`(Models/Project.swift), `NarrationText.lines`/`summaryBeats`, `ScriptService.localDraft`/`PromptLibrary.payload`, `ScriptQuality.factCorpus`/`summaryCoverage`.
- 정본: 이 문서 + `docs/SCRIPT.md`(대본 규칙), `docs/analysis/PICK_2026-12-13_LESOWN.md`(P2 근거).
- 예외: 요약이 없거나 전부 마케팅 문장이면 기존 features 경로로 폴백한다. 새 모델·API 호출은 없다.

## [NEXT]

1. [x] `PickPayload.aiSummary` 관대한 디코드 + `NarrationText.lines(summary:)` + 로컬 초안 매핑 + 프롬프트 격리 + 회귀 테스트.
2. [x] 비트시트 주입: `NarrationText.summaryBeats`가 숫자+단위 불릿만 `beats[]`로 만들고, 생성 후 `summaryCoverage` 미달이면 1회 repair.
3. [x] 실측 입력 `~/Downloads/picjson.json`에서 비트 46dB·34시간·12mm 추출, "초장续航" → "초장" 정제 확인.
4. [ ] 실기: 같은 JSON으로 앱에서 생성해 대본 3장면 이상에 요약 고유 스펙(46dB, 12mm)이 실제로 나오는지 사용자 확인.
5. [ ] LLM 경로(로컬 8795)에서 `<product_data>` 격리와 요약 번역 품질 확인.

