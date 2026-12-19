# PLAN — 대본(Script)과 자막(Subtitle) 분리

> 작성: 2026-12-14
> 상태: 승인(에이전트 권장안으로 확정, 사용자 지시 "대본은 AI 요약, 자막은 대본 요약")

## 변경 1줄
장면에 **대본(`Scene.text`)** 과 **자막(`Scene.subtitle`)** 을 별도 필드로 두고, TTS·음성 미리보기는 대본을, 화면 캡션·SRT·번인 자막은 자막을 쓴다. 자막이 없으면 대본에서 결정적으로 파생한다.

## 영향 3줄
1. **참조 지점**: `Scene`(`Models/Project.swift:687`)에 `subtitle: String?` 추가 → `FrameComposer.drawSubtitle`(1169), `PreviewCanvas.captionText`(37), `ExportExtras` SRT, `FinishView` 타임라인·장면 편집, `ComposeView` 편집기, `TimelineBuilder.swift:51`이 자막을 읽는다. TTS·`VoicePreview`·`AppModel` 장면 음성은 계속 `text`를 읽는다.
2. **정본 위치**: 길이·문체 규칙은 `docs/SCRIPT.md`(대본/자막 절 분리), 파생·정규화 로직 정본은 `Services/NarrationText.swift`(`caption(for:limit:)`), 품질 게이트는 `Services/ScriptService.swift`의 `ScriptQuality`(대본 예산·자막 예산 별도 이슈).
3. **예외 조항**: 구 프로젝트 파일은 `subtitle` 키가 없어 `nil`로 디코드되고, 그때는 지금처럼 `text`에서 파생한다(파괴적 변경 없음). LLM 응답 계약은 **대본만** 유지한다(자막은 항상 로컬 파생 → API 비용·실패 지점 증가 없음).

## 배경
현재 `Scene.text` 하나가 TTS 입력·화면 자막·SRT·80자 제한을 동시에 담당한다. 그래서
- 80자 캡에 맞추려고 대본을 줄이면 말이 끊긴다(예: "또한 …", 조사 생략).
- 반대로 대본을 자연스럽게 쓰면 자막이 화면을 덮는다.

해결: **대본은 화면을 보며 말하는 문장**(1~2문장, 예산 140자), **자막은 그 대본을 화면용으로 줄인 것**(1줄 ≤ 42자, 2줄 ≤ 80자).

## 설계

### 1. 데이터 모델
```swift
/// Screen caption. Optional so older projects decode; nil means
/// "derive from `text`".
var subtitle: String?
```
- `project.yml` 변경 없음(순수 Swift 필드).
- 하위 호환: `Scene`은 `Codable` 합성 디코더 → 키 없으면 `nil`. 기존 프로젝트·테스트 픽스처 그대로 통과.

### 2. 파생 정본 (`NarrationText`)
```swift
static func caption(for script: String, limit: Int = 80) -> String
```
- 절 경계(`,`, `.`, `·`, `—`, `그리고/also`, 공백)에서 자른다.
- `limit` 이하면 그대로, 넘으면 **첫 절 + 핵심 명사구**로 축약하고 말줄임표를 붙이지 않는다(캡션에 `…` 금지).
- 가격·수치 토큰은 자르지 않는다(`350니트`가 `350`으로 남지 않게 토큰 단위 절단).
- 빈 대본 → `""` (렌더는 캡션 생략).

### 3. 쓰는 곳 분리
| 용도 | 소스 |
| --- | --- |
| TTS 합성, 음성 미리보기, 나레이션 오디오 | `text` (대본) |
| 번인 자막(`FrameComposer`), 프리뷰 캡션(`PreviewCanvas`) | `subtitle ?? caption(for: text)` |
| SRT(`ExportExtras`) | 동일 |
| 자막 길이 카운터(Compose/Finish) | 표시 중인 자막 기준 |
| 장면 재생성 프롬프트 | `text` (대본) |

### 4. 생성 경로
- `ScriptService.localDraft`/`localRewrite`: 대본 문장을 자연스럽게 쓰고(연결어 허용), `subtitle`을 `NarrationText.caption(for:)`로 채운다.
- LLM 응답: 대본만 받는다(계약 유지). 수신 후 `subtitle`을 로컬 파생해 채운다.
- 사용자가 대본을 고치면 `subtitle`이 **자동 파생값과 같을 때만** 다시 파생한다(수동 편집 보존).

### 5. 품질 게이트
- 대본: 길이 예산 140자(초과 시 `scriptTooLong`), 자연스러움 우선.
- 자막: 80자(초과 시 `captionTooLong` — 별도 이슈 종류), 문장 부호로 끝나지 않아도 됨.
- 가격 1회·과장 금지 게이트는 대본 기준 그대로.

## NEXT
- [x] `Scene.subtitle` 추가 + `NarrationText.caption(for:limit:)` 구현.
- [x] 렌더·SRT·프리뷰·편집 UI를 자막 소스로 전환.
- [x] `ScriptService` 생성 경로에서 자막 채우기 + 길이 게이트 분리.
- [x] 테스트: 파생(절 경계·80자·빈 대본·수치 보존), 대본 140자 허용, 렌더/SRT가 자막을 쓰는지, 구 프로젝트 디코드.
- [x] 전체 `xcodebuild test` → v0.4.0 마감(AI 요약 + 대본/자막 분리).
- [ ] 사용자 실기 확인: LESOWN/QCY JSON에서 자막이 대본보다 짧고 문장이 자연스러운지, SRT가 `subtitle`을 쓰는지.
- [ ] `SceneFactory.estimatedDuration`이 대본 140자에서도 자막 싱크를 유지하는지 실측(짧은 장면 클램프 확인).
