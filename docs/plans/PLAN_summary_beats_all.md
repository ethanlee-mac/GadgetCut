# PLAN — 요약 사실 줄 전부를 장면으로 (숫자 없는 줄 포함)

## 변경 1줄
`NarrationText.summaryBeats`가 숫자·단위가 없는 사실 줄도 버리지 않고, 마켓 문구를 그대로 읽지 않는 로컬 재작성 비트로 만든다. 요약 사실 줄마다 1장면.

## 영향 3줄
- 참조 지점: `NarrationText.summaryBeats`/`spokenBeat`/`beatCaption`/`beatTopic`, `ScriptService.localDraft`(비트 1개=장면 1개), `ScriptService.summaryCoverage`(spec 대신 비트 식별자로 매칭), `PromptLibrary payload`의 beat 목록, `ScriptQualityTests`의 비트 기대값.
- 정본/규칙: 가격·할인·과장 문구는 계속 제외(`isSummaryFact`). 숫자 없는 줄은 `topic`(명사구)을 남기고 술어를 제거한 뒤 로컬 템플릿으로 나레이션·자막을 만들어 `verbatimFeature`를 피한다. 장면 수 상한 12, 요약 커버리지 최소 3.
- 예외 조항: AI 요약에 사실이 3줄 미만이면 기존 5비트 템플릿 폴백을 유지한다. LLM 응답이 비트를 빠뜨리면 기존처럼 `.missingSummary` 1회 보정.

## 설계
1. `SummaryBeat.spec`을 `String?`로 바꾸지 않고 `spec: String`(측정 없으면 빈 문자열) + `measured: Bool { !spec.isEmpty }`를 둔다. 호출부 변경을 최소화하고 기존 `map(\.spec)` 계약을 유지한다.
2. `summaryBeats`에서 spec이 없으면 `phraseTopic(in:)`으로 술어·채움말·마지막 조사를 제거한 명사구를 만들고, `line`은 정리된 원문(프롬프트 재료)으로 둔다.
3. `spokenBeat`(비측정): 한국어 `"{topic}까지 갖췄습니다"`, 영어 `"{topic} is part of the package"`. `beatCaption`(비측정): topic 그대로(80자 상한).
4. `summaryCoverage`는 측정 비트는 spec, 비측정 비트는 정규화 topic으로 장면 텍스트를 매칭한다.
5. 테스트: 숫자 없는 방수·색상·앱 지원 줄이 비트로 남는지, 나레이션≠자막이며 원문 복사가 아닌지, 커버리지가 비측정 비트를 세는지.

## [NEXT]
1. `NarrationText` 비트 확장 구현 → `ScriptService` 커버리지·프롬프트 조정 → 테스트 갱신.
