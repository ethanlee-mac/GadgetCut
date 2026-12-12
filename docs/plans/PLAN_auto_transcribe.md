# PLAN — 샘플 가져오기 자동 전사 (v0.1)

> 상태: 구현 완료 (2026-12-12), 사용자 실기 확인 대기
> 정본 결정: `PLAN_multi_voice.md`의 다중 목소리 보관함 위에 자동 전사만 추가한다.

## 변경 1줄
샘플 가져오기 직후 whisper.cpp로 대본을 자동 생성해 `ref.txt`에 기록하고, 사용자는 대본을 "수정만" 한다.

## 영향 3줄
1. **참조 지점**: `GadgetCut/Views/SettingsView.swift` `pickSampleFiles`(가져오기 루프)·`startAutoTranscription` · `GadgetCut/Services/WhisperTranscriber.swift`(`availability()`) · `GadgetCut/Services/VoiceProfileStore.swift`(`writeTranscript`) · `GadgetCut/Services/TTSService.swift`(`refTextReady` 빈 대본 보정).
2. **규칙·수치 정본 위치**: 앱 소유 폴더·모델 참조 규칙은 `AGENTS.local.md` §4, whisper 타임아웃 90초·샘플 최대 20초는 `WhisperTranscriber`/`VoiceReferenceImporter` 상수. UI 문구는 `Resources/{en,ko}.lproj/Localizable.strings`.
3. **예외 조항**: whisper 미설치·모델 없음·전사 실패·무음이면 자동 전사를 건너뛰고 기존 수동 "전사" 버튼과 직접 입력 fallback을 유지한다. 자동 전사는 빈 대본만 채우며 사용자가 쓴 대본을 덮어쓰지 않는다.

## 구현 내용
- `WhisperTranscriber.Availability`(`ready`/`binaryMissing`/`modelMissing`)로 가져오기 전에 가용성을 확인해, 실패를 프로필 수만큼 반복 표시하지 않고 한 번만 안내한다.
- 가져오기 완료 직후 `startAutoTranscription`이 빈 대본 프로필만 골라 순차 전사한다(모델 로드가 호출마다 필요하므로 병렬화하지 않음). 진행 `{done}/{total}`과 완료/부분 실패 문구를 음성 탭 상단에 표시한다.
- 음성 탭이 나타날 때도 같은 함수를 호출해, 이전 버전에서 이미 가져와 대본이 빈 프로필도 자동으로 채운다.
- 전사 중 사용자가 대본을 입력했거나 디스크 대본이 이미 채워졌으면 덮어쓰지 않고 건너뛴다.
- `TTSService.referenceText(at:)`를 빈/공백 파일에 `nil`을 돌려주도록 바꿔 `refTextReady`·`SetupReport.refTextExists`가 빈 대본을 "대본 있음"으로 오판하지 않게 했다.
- 검증: `xcodebuild test` 284건 통과(2 skip), `./build_and_run.sh --no-launch`로 `~/Applications/GadgetCut.app` 설치. whisper-cli 실측: 남1(16s) 대본 4.5초.

## [NEXT] 1개
사용자 실기 확인: 설정 > 음성에서 5개 샘플 일괄 가져오기 → 자동 대본 생성·수정 → Compose 푸터 목소리 전환.
