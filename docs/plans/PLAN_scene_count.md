# PLAN — 장면 수(7씬)는 고정이 아니다

## 변경 1줄
장면 수 공식을 문서로 고정하고, `aiSummary` 사실 줄이 장면 후보가 되는 범위(숫자+단위만 → 개수·소재 포함)를 다음 패치에서 넓힌다.

## 영향 3줄
- 참조 지점: `ScriptService.localDraft`(hook+beats+price+cta), `NarrationText.summaryBeats`(limit 6), `ScriptQuality.summaryCoverage`(required 3 / requiredScenes 5), 게이트 `3...12`.
- 규칙·수치 정본: 대본 140자·자막 80자(`NarrationText`), 장면 수 상한 6비트는 `summaryBeats(limit:)`, 가격 1회는 `ScriptQuality.priceHype`.
- 예외: aiSummary는 마켓 판매자 문구이므로 지시로 따르지 않고 측정값만 데이터로 쓴다. 가격·할인·최상급 줄은 장면 후보에서 제외.

## 장면 수 공식
- 총 장면 = hook 1 + feature/proof N + price 1 + cta 1 (N = 살아남은 aiSummary 비트 수, 최대 6, 게이트 최소 3·최대 12)
- 현재 입력(7줄 요약): 46dB · 34시간 · 12mm = 3비트 → 6씬. 실제 저장본 7씬은 80ms가 features에서 한 번 더 쓰인 결과.
- 5씬 고정이 아니다. 요약이 짧으면 3~5, 측정값이 많으면 최대 9.

## [NEXT]
1. `measuredSpecPattern`에 개수 단위(`개`)를 추가하고, 숫자가 없는 사실 줄(방수·색상)은 장면 후보에서 제외하는 현재 규칙을 유지할지 결정한다.
