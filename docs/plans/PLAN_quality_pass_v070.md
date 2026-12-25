# PLAN — v0.7.0 결과물·가져오기 품질 패스

> 상태: 완료 (v0.7.0 · 2026-12-19 전체 테스트 통과·설치 완료) · 날짜: 2026-12-19 · 대상: v0.7.0
> 변경 1줄: 모든 영상 프레임 하단에 씬 번호·키워드·진행을 묶은 **챕터 레일**을 추가하고, `gadgetcut_plan` 가져오기 흐름·가져온 프로젝트 내용·관련 UI 문구를 한 번에 정리한다.
> 영향 3줄:
> - 참조 지점: `GadgetCut/Services/FrameComposer.swift`(하단 레일·안전 영역), `GadgetCut/Views/ImportView.swift`(계획 카드·상태·연결 안내), `GadgetCut/Views/FinishView.swift`(Side 참고 패널·내보내기 안내), `GadgetCut/App/AppModel.swift`(가져오기 상태), `GadgetCut/Resources/*.lproj/Localizable.strings`(en/ko).
> - 규칙·수치 정본: `PickImportService.swift`·Pick JSON v2·LLM 대본·TTS·Export 동작 불변. `hooks`/`ctas`/`thumbnailCopy`/`descriptionPoints`/리뷰는 계속 **수동 적용만** 하고 자동 덮어쓰기 금지. 버전은 `./tools/version.sh`만 사용하고 `docs/CHANGELOG.md`를 같은 버전으로 갱신한다.
> - 예외 조항: 하단 챕터 레일은 영상 컴포지션 오버레이이므로 앱 화면 목업 대상이 아니다. 기존 화면의 문구·간격·상태 표시만 다듬고 새 화면/전면 리디자인은 하지 않는다.
> - [NEXT]: `ImportView`의 계획 선택/연결 상태·가져오기 요약(씬/레이아웃/미디어/리뷰)·진행/완료/실패 표시를 정리하고 `FinishView`의 Side 참고 패널·9:16/내보내기 안내 문구를 보강한 뒤 en/ko 문자열을 동기화하고 전체 테스트를 실행한다.

## 1. 사용자 피드백

1. 가져오기 흐름/UX가 불편하다.
2. 결과 영상/미리보기가 밋밋하고 하단이 비어 보인다.
3. 가져온 프로젝트 내용이 계획만큼 풍부하게 느껴지지 않는다.
4. UI·문구·디자인이 결과물의 완성도와 맞지 않는다.

`gadgetcut_plan` 계획은 씬별 `layout`·`keyword`·`subtitle`·`durationHint`·`mediaHint`를 제공하지만, 일반 Pick JSON은 `ScriptService.localDraft`의 5비트 기본 템플릿을 써서 연출 정보가 적다. 이번 패스는 그 차이를 숨기지 않고, 두 경로 모두에 공통으로 적용되는 하단 구조와 가져오기 안내를 개선한다.

## 2. 하단 챕터 레일

- 모든 일반 씬과 레이아웃 씬에 동일하게 그린다.
- 구성: 좌측 `02 / 10` 씬 번호, 씬 `keyword` 칩(있을 때), 우측 또는 하단에 10분할 진행 세그먼트.
- 위치: 1080p 기준 하단 안전 영역. 세로(9:16)와 가로(16:9) 모두 같은 규칙을 쓰고, `scale`로 축소한다.
- 기존 `drawProgress`의 가는 선을 레일로 흡수해 중복을 없앤다. 우상단 카운터는 유지하되 레일과 정보가 겹치지 않게 한다.
- 자막은 기존 사용자 설정 위치(`y = 0.84` / `0.76` 기본값)를 유지한다. 레일은 자막을 가리지 않도록 하단 가장자리에 둔다.
- `specCard`/`comparison`/`statHighlight`/`topHook`의 카드가 하단 레일과 겹치면 카드 기준선을 레일 높이만큼 위로 올린다.
- 미리보기와 Export가 같은 `FrameComposer`를 쓰므로 별도 렌더 경로를 만들지 않는다.

## 3. 가져오기 흐름/UX

- 계획 파일이 없을 때와 Pick JSON 연결이 안 됐을 때의 상태를 한 줄로 명확히 표시한다.
- `gadgetcut_plan 선택…`과 `Pick JSON 연결`의 역할을 구분하고, 계획만 먼저 가져와도 된다는 점을 안내한다.
- 가져오기 후 요약 카드에 씬 수·레이아웃 수·미디어 연결 수·리뷰 첨부 여부를 표시한다.
- 가져오기 진행 중/완료/실패 상태를 같은 위치에서 보여 주고, 실패 시 기존 프로젝트를 건드리지 않는다는 규칙을 유지한다.

## 4. 가져온 프로젝트 내용

- Side 필드(훅·CTA·썸네일 문구·설명 포인트·리뷰)는 계속 참고용으로만 보관하고, 사용자가 명시적으로 적용할 때만 프로젝트에 반영한다.
- FinishView에서 Side 참고 패널의 존재와 적용 버튼을 더 잘 보이게 하고, 적용 후 되돌릴 수 있는 범위를 명확히 한다.
- 씬별 `keyword`/`subtitle`/`layout`/`mediaHint`가 실제 프로젝트에 반영됐는지 요약에서 확인할 수 있게 한다.

## 5. UI·문구·디자인

- 9:16 전환과 내보내기 위치를 사용자가 놓치지 않도록 기존 화면 안에서 안내 문구를 보강한다.
- en/ko 문자열을 동시에 갱신한다.
- 새 화면이나 전면 리디자인은 하지 않는다. 필요한 경우 별도 HTML 목업 승인 후 진행한다.

## 6. 검증

- `FrameComposer` 렌더 테스트: 일반 씬·레이아웃 씬·가로/세로·자막 유무에서 레일이 그려지고 카드와 겹치지 않는지 확인.
- 기존 `GoldenFrameTests`, `OverlayStyleTests`, `WordCaptionRenderTests` 회귀 유지.
- `ShortsPlanImportTests` 26개와 기존 에러 코드 테스트 유지.
- 전체 `xcodebuild test` 통과 후 `./tools/version.sh minor`, `docs/CHANGELOG.md`, `./tools/install.sh`로 설치.
