# PLAN — 전체 리팩터링·버그 감사 (2026-12-12)

> 상태: 진행 중. 사용자 자리 비운 30분 동안 자율 수행.
> 범위: `GadgetCut/` 전체 22.7k줄. 동작 변경 없는 안전한 정리 + 확인된 버그 수정만. 테스트 284건 baseline 유지.

## 변경 1줄
30분 감사 창에서 서비스·모델·뷰의 상태/동시성/파일 처리 버그를 찾아 고치고, 반복되는 중복·죽은 코드를 안전하게 정리한다.

## 영향 3줄
1. **참조 지점**: `AppModel`(1903줄), `FrameComposer`(1691), `SettingsView`(1656), `FinishView`(1579), `ComposeView`(1244), `ExportService`(1025), `TTSService`(870), `ProjectStore`/`Project.swift`(1163).
2. **규칙·수치 정본**: 성능 예산 `AGENTS.local.md` §3, 파일 소유권 §4, 테스트는 `GadgetCutTests/` 284건(2 skip) baseline.
3. **예외 조항**: 실기(화면·재생·녹음·Export 결과물) 판정은 사용자. 에이전트는 테스트·빌드·설치까지. 대규모 파일 분할은 동작 위험이 커서 이번 창에서는 보류하고, 버그·중복 제거 우선.

## 감사 체크리스트
- [ ] Swift 6 동시성: actor 경계·`@MainActor` 누락·`Task` 캡처
- [ ] 파일/리소스: 임시 파일 누수, 부분 쓰기, 원자적 저장
- [ ] 상태: SwiftUI `@State` 초기화·`onChange` 루프·시트 재진입
- [ ] 마이그레이션: 설정/프로젝트 decode 누락 키, 손상 JSON
- [ ] 에러 처리: 무시된 `try?`, 사용자에게 안 보이는 실패
- [ ] 중복 코드: 문자열 치환 헬퍼, 경로 해석, 시간 포맷

## [NEXT]
1. 병렬 읽기 감사(서비스/뷰·상태/음성) → 2. 재현 가능한 버그만 수정 + 테스트 추가 → 3. 전체 테스트·빌드·설치 → 4. 로컬 커밋.

## 재개 기록 (compaction 후, 2026-12-12)
- **변경 1줄**: 음성 계층(`VoiceProfileStore`/`VoiceReferenceRecorder`/`VoicePreviewMixer`/`WhisperTranscriber`/`TTSService` 캐시)의 임시파일·캐시 누수와 상태 경합을 점검해 재현 가능한 버그만 고친다.
- **영향 1 — 참조 지점**: `GadgetCut/Services/{VoiceProfileStore,VoiceReferenceRecorder,VoicePreviewMixer,WhisperTranscriber,TTSService}.swift`, 호출부 `SettingsView.voiceTab`·`AppModel.voiceConfiguration`.
- **영향 2 — 규칙·수치 정본 위치**: `AGENTS.local.md` §3(TTS RTF 0.8·렌더 피크 메모리)·§4(앱 소유 폴더만 삭제, 모델 읽기 전용), 파일 소유권 `tts/voices/{id}`, 테스트 baseline 284건.
- **영향 3 — 예외 조항**: 실기(녹음·재생·가져오기) 판정은 사용자. 대규모 파일 분할(AppModel/FrameComposer/SettingsView)은 동작 위험으로 보류. 캐시 축출은 삭제 범위를 `tts/cache`·`tts/preview` 하위로 제한.
- **[NEXT]**: 위 5개 파일의 임시파일·캐시·Task 취소 경로를 확인해 수정 목록 확정 → 수정 + 회귀 테스트 → 전체 테스트·빌드·설치 → 로컬 커밋.

## 감사 결과 (2026-12-12 완료)

### 수정 완료
1. **Export 행(hang)**: `ExportService.renderVideo`가 `isReadyForMoreMediaData`를 무한 대기하던 경로에 writer 상태 확인·`Task.checkCancellation()`·30초 deadline을 추가. `finishWriting` semaphore 120초 타임아웃 시 `cancelWriting()` 후 throw.
2. **이미지 width 병합**: `ProductPageExtractor`가 같은 URL의 여러 width 보고 중 **첫 값**을 쓰던 것을 `max`로 변경. 220px 썸네일이 먼저 오면 1400px 원본이 탈락하던 문제. 회귀 테스트 추가.
3. **LLM 취소 무시**: `ScriptService.generate`/`rewriteScene` 재시도 루프가 `CancellationError`를 네트워크 실패로 오인해 재호출·에러 표시. 취소 시 즉시 throw(rewrite는 local fallback 반환).
4. **미녹음 프로필 삭제 불가**: `VoiceProfileStore.delete`가 폴더 존재를 전제로 throw → 대본 없이 추가만 한 프로필 row를 지울 수 없던 dead-end. 존재 가드 + 레거시 파일 보존 테스트 추가.
5. **가져오기 실패 잔여물**: `importSample` 실패 시 `.import-*.wav`와 빈 `voices/{id}` 폴더 정리(`discardFailedImport`), 너무 짧은 녹음의 `.recording-*.wav` 제거, 녹음 저장 실패 경로 임시파일 정리.
6. **whisper stderr 데드락**: `WhisperTranscriber.transcribe`가 64KB 파이프를 읽지 않아 대용량 로그에서 교착 가능. stderr를 임시 파일로 우회, exit/timeout은 actor `ExitState`로 단일 resume, launch 실패 시 핸들 정리.
7. **VideoSource.restart 실패 시 검은 프레임**: `FrameComposer`의 `restart` 실패 시 `lastImage`를 유지해 마지막 디코드 프레임을 재사용.
8. **TTS say 폴백 캐시 오염**: setup 미완성 시 만든 `say` 음성이 엔진 캐시 키(`qwen-…`)에 저장되어, 모델·레퍼런스를 고친 뒤에도 시스템 음성이 재생되던 문제. 폴백은 `say-…` 별도 키에 저장하고, 폴백 캐시도 재사용. 회귀 테스트 추가.
9. **TTS 캐시 무제한 증가**: `prepareCacheDirectory`에서 1회 `trimCache` 실행. 30일 초과 삭제, 2GB 초과 시 오래된 것부터, 최근 24시간 파일은 크기 상한에서 보호. 관련 테스트 3건 추가.

### 확인했으나 수정 보류 (위험 대비 이득 낮음)
- `TTSSynthesisGate.acquire` 취소 불가: 취소돼도 슬롯 획득 후 즉시 `checkCancellation`으로 release되어 손실이 1회 합성 시간뿐. 취소 가능 게이트는 교착 위험이 커서 보류.
- `say`/`whisper` `waitUntilExit()` actor 블로킹: 폴백 경로(수 초)에서만 발생. 실측 문제 없음.
- `isPlausible` 영어 하한: 문자 수 기반 추정이라 짧은 영문에서 오탐 가능. 실측 사례 없어 보류.
- `applySpeed` 기대 프레임: offline time-pitch 렌더의 근사치, 20,000회 guard로 종료 보장. 실측 품질 확인 항목.
- 프리뷰 트랙 24h 정리는 이미 `VoicePreviewMixer.cleanup`에 구현되어 있음(추가 조치 불필요).

10. **time-pitch 배속 배율 불일치**: `applySpeed`가 `AVAudioUnitTimePitch.rate`만 0.25~4.0으로 클램프하고 기대 프레임은 원래 `factor`로 계산해, 설정 파일에 범위 밖 값이 남아 있으면 렌더 루프가 guard 상한(20,000회)까지 도는 문제. 클램프 값을 한 번 계산해 양쪽에 함께 사용.

### 검증
- 전체 `xcodebuild test`: **291건 실행, 2 skip, 0 실패**. (`TEST SUCCEEDED`)
- `./build_and_run.sh --no-launch` → `~/Applications/GadgetCut.app` 재설치.
- 실기 판정(녹음·재생·가져오기·미리보기·Export)은 사용자 몫.

## 감사 2차 — 뷰·저장 계층 (2026-12-12)

### 수정 완료
1. **씬 전체 삭제가 저장되지 않음**: `AppModel`의 디바운스 sink와 `flushAutosave`가 `scenes.isEmpty`면 저장을 건너뛰어, 씬을 모두 지운 뒤의 편집이 유실되고 재오픈 시 이전 스냅샷의 씬이 되살아났다. 패키지에 속한 문서(`projectURL != nil`)는 빈 씬도 저장하고, 저장 전 새 프로젝트만 스냅샷에서 제외. 회귀 테스트 `testDeletingEverySceneIsAutosaved`.
2. **썸네일 스튜디오 편집 유실**: 편집이 로컬 `@State`에만 있어 Done 대신 Esc/창 닫기로 시트를 닫으면 사라졌다. `.onDisappear(perform: commit)` 추가.
3. **라이브러리 이름 변경이 오토세이브를 무효화**: `updateTitle`이 `touch()`로 `project.json`의 `updatedAt`을 올려, 더 최신인 `autosave.json` 편집분이 로드에서 무시됐다. `updatedAt`을 올리지 않고, 스냅샷이 있으면 새 이름을 스냅샷에도 기록. 회귀 테스트 `testUpdateTitleKeepsNewerAutosaveEdits`.
4. **목소리 프로필 전환 시 미저장 대본 유실**: 대본은 로컬 상태라 프로필을 바꾸면 저장하지 않은 편집이 사라졌다. 전환 전 이전 프로필의 편집분을 자동 저장(`persistPendingProfileScript`). 오디오·대본이 모두 없는 새 프로필의 안내 문구는 저장하지 않는다.

### 확인했으나 수정 보류
- `PickPayload` 디코더의 `try?` 남용: 타입이 어긋난 JSON이 빈 미디어로 조용히 통과한다. 엄격 디코드는 기존 Pick JSON 호환성을 깨뜨릴 수 있어, 실제 위반 샘플을 확보한 뒤 별도 작업으로 다룬다.
- `Project.schemaVersion` 미사용: 현재 버전은 1뿐이고 마이그레이션 대상이 없다. 구조 변경 시 `ProjectMigration`과 함께 도입한다.
- 좌우 폭이 다른 여러 width 보고는 `max` 병합으로 해결(1차).

### 검증 (2차)
- 전체 `xcodebuild test`: **293건 실행, 2 skip, 0 실패**.
- `./build_and_run.sh --no-launch` → `~/Applications/GadgetCut.app` 재설치.
