# PLAN — 장면 미디어 다양화 · 대본/자막 분리 · 요약 비트 장면화

> 접수: 2026-12-14 사용자 항의
> "전혀 참고 하지 않은 것 같은데? 그리고 장면도 동일 하고.. ai 요약 가지고 만들면 장면이 더 많아야 하는거 아닌가?? 그리고 대본과 나레이션이 동일하게 나왔는데?? 뭐가 개선된건지 전혀 모르겠음"

## 변경 1줄
`SceneFactory`의 `images[index % images.count]` 순환 배정을 커서 기반 무중복 배정으로 바꾸고, 자막을 대본과 다른 호흡(키워드 강조)으로 파생시키며, 요약 비트 수만큼 장면을 늘린다.

## 영향 3줄
1. **참조 지점**: `GadgetCut/Services/TimelineBuilder.swift`(`SceneFactory.scenes`, `estimatedDuration`), `GadgetCut/Services/NarrationText.swift`(`caption(for:)`, `summaryBeats`), `GadgetCut/Services/ScriptService.swift`(`beats[]` 주입·repair), `GadgetCut/Services/BrollPlanner.swift`(영상 커서 — 이미 소진 기반이라 유지).
2. **정본 위치**: 요약 설계는 `docs/plans/PLAN_ai_summary.md`, 대본/자막 분리는 `docs/plans/PLAN_script_vs_subtitle.md`, 품질 원인은 `docs/plans/PLAN_quality_v3.md`. 수치 예산(대본 140자 / 자막 80자)은 `NarrationText`.
3. **예외 조항**: 가격은 사실만·price 장면 1회 유지. 미디어가 장면 수보다 적으면 중복이 불가피하므로 "가능한 한 무중복"이 규칙이고, 중복 시 최소 간격을 벌린다. 영상은 `BrollPlanner` 소관이라 이미지 배정 규칙을 침범하지 않는다.

## 원인
- `SceneFactory`가 `images[index % images.count]`로 배정 → 7장면 중 scene 0·4가 같은 파일(`FA7E9C99…`), 22개 중 5개만 사용.
- `caption(for:)`가 80자 이하 대본을 원문 그대로 반환 → 대본 = 나레이션 = 자막(문자열 동일).
- 장면 수가 고정 7개(hook/feature×n/proof/price/cta) → 요약 7줄을 넣어도 장면이 늘지 않음.

## [NEXT]
1. ~~`SceneFactory` 이미지 배정을 커서 + 최소 간격으로 교체 + 회귀 테스트.~~ 완료
2. ~~`caption(for:)`에 키워드 강조·구절 분리 규칙 추가(대본과 문자열이 같아지지 않게).~~ 완료
3. ~~요약 비트 수 → feature/proof 장면 수 상향 규칙 + 테스트.~~ 완료
4. ~~테스트·빌드·설치(version patch)·CHANGELOG 후 결과 보고.~~ 완료 (v0.4.2)

## 구현 결과 (v0.4.2)

### 1. 이미지 배정 — `SceneFactory.mediaPicks(images:sceneCount:)`
- `index % images.count` 순환 제거. `round(i * (count-1) / (sceneCount-1))`로 갤러리 전체에 균등 분산.
- 이미지 수 ≥ 장면 수면 **중복 0**. 이미지가 장면보다 적을 때만 최소 간격 반복.
- 테스트: `TimelineTests` — 무중복·균등 배분 4건. 실측(22장/7장면)에서 5장 → 7장 사용.

### 2. 대본 ≠ 자막 — `spokenBeat` / `beatCaption` / `hangulHeadline`
- 한글 자막은 대본 문장을 복사하지 않는다. 대본은 서술절을 유지하고, 자막은 **수치 + 명사구 헤드라인**으로 재구성.
- 스펙이 문장 앞에 오는 요약 불릿은 순서를 뒤집어(`주제 · 스펙`) 자막을 만든다 → 나레이션과 문자열이 겹치지 않는다.
- 대본 예: `46dB, 하이브리드 ANC로 소음을 차단합니다` / 자막: `46dB 하이브리드 ANC로 소음`
- 대본 예: `80ms 저지연 게임 모드` / 자막: `저지연 게임 모드 · 80ms`
- 테스트: `ScriptQualityTests.testSummaryBeatLinesLeadWithTheSpecAndCaptionsDiffer`, `NarrationTextTests` 캡션 예산.

### 3. 요약 비트 = 장면 1개 — `summaryBeats` / `spokenBeat` / `SummaryCoverage`
- `summaryBeats(limit: 6)`가 계측 스펙(숫자+단위)을 가진 불릿만 비트로 채택, 비트당 feature/proof 장면 1개 생성.
- 5줄 요약 → hook + 5 + price + cta = **8장면**. 기존 7장면 고정에서 확장.
- **`ms`(밀리초) 단위 누락 버그 수정**: `80ms`가 스펙으로 인식되지 않아 비트·커버리지에서 탈락하던 문제. `measuredSpecPattern`/`hasMeasuredSpec`을 단일 패턴으로 통합.
- 비트 문장은 마케팅 원문을 그대로 읽지 않는다: 후치 술어(`지원합니다`/`재생됩니다`)·채움말(`더`/`최대`)·마지막 조사를 제거하고 `스펙 + 명사구`로 재작성 → `.verbatimFeature` 게이트 0건.
- 스펙이 문장 중간에 있는 경우 `스펙, 원문절` 형태로 스펙을 앞세운다.
- 게이트: `requiredScenes = min(beats.count, 5)`(4비트 이상일 때), `sceneSpread` 미달 시 `.missingSummary` 1회 repair.
- 테스트: `testLocalDraftGivesEverySummaryBeatItsOwnScene` (5줄 요약 → 8장면, 커버리지 5/5, spread 5, verbatim 0).

## 남은 일
- LLM 경로 실측: 3개 이상 Pick에서 "같은 초 반복" 여부 확인.
- `SceneFactory.estimatedDuration`과 140자 대본 싱크 재확인.
- LLM `description` 수치 낭독(P2).
