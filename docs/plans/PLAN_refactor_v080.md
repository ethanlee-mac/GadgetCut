# PLAN — v0.8.0 대량 리팩토링 (문서 동기화 → 버그 → 성능 → 안정성)

- **변경 1줄:** 문서·전체 소스의 불일치를 먼저 0건으로 맞춘 뒤, 버그·성능·안정성 순으로 감사→수정→검증을 4단계로 완료한다.
- **영향:**
  - 참조 지점: `README*.md`, `docs/*.md`, `docs/landing/**`, `GadgetCut/**`, `GadgetCutTests/**`, `tools/**`, `project.yml`.
  - 규칙·수치 정본: `AGENTS.local.md`(성능 예산·배포/설치 규칙), `docs/PRD.md`·`docs/DESIGN.md`·`docs/IMPORT.md`·`docs/SCRIPT.md`, `project.yml`(버전 정본), `docs/TODO.md`·`docs/CHANGELOG.md`. 기준선 v0.7.5(130), 테스트 461개(2 스킵, 0 실패) → 결과 v0.8.0(135), 테스트 481개(2 스킵, 0 실패).
  - 예외 조항: 기능·UI·Pick JSON v2/`shorts_plan.json` 계약·기존 프로젝트 호환을 깨지 않는다. Export/TTS/렌더 경로 변경은 회귀 테스트로 보호한다. main 직접 push 금지, 버전 변경은 `./tools/version.sh`만 사용, 앱 설치는 `~/Applications/GadgetCut.app`만.

## 단계별 실행 결과 (완료 · 2026-12-26)

### 1단계 — 문서 ↔ 전체 소스 동기화 (완료 · 커밋 `f0480e6`)
- [x] 빌드 명령(README en/ko): `build_and_run.sh`와 `tools/install.sh` 역할 구분.
- [x] 랜딩 히어로 CTA v0.7.3 → v0.7.5 DMG 링크·문구 수정.
- [x] `docs/api/README.md` LLM 타임아웃 120s/240s·최대 2회 시도로 수정.
- [x] `docs/SCRIPT.md` 설정 탭 이름(`설정 > 대본`)·재시도/타임아웃 설명 수정.
- [x] `docs/DESIGN.md` 자막 프리셋 4종·설정 탭·내보내기 창 높이(560) 수정.
- [x] `docs/IMPORT.md` `description`·`aiSummary` 모두 빈 경우 경고 문구 수정.
- [x] `tools/verify/docs_sync.py` 추가: 버전/빌드·DMG 링크·로컬라이즈 키/플레이스홀더·상대 링크·저장소 경로·랜딩 로컬 자산 검사.
- [x] `docs/PRD.md`의 구버전 서술(스타일 3종→프롬프트 3종)과 이후 기능(FR-19~21) 동기화.
- [x] `docs/plans/PLAN_v0.1_macos.md` 역사 문서 표시 + TTS 단일 엔진·LLM 타임아웃/재시도 현재 소스와 일치.
- [x] `docs/api/README.md` Openverse 쿼리(`page_size=20`), TTS 요청 필드(`refAudio`·`refText`·Qwen 옵션), Referer/캐시 경로, 번역 응답 스키마를 소스와 대조.
- [x] `docs/TODO.md` 최근 완료(v0.7.x·VoxCPM2 제거) 갱신.
- [x] `error_message_{en,ko}.json`가 앱 코드에서 미사용임을 확인 → 레거시 파일 2개 제거, `error.*` 키 카탈로그로 단일화.
- [x] `docs/IMPORT.md`·`docs/SCRIPT.md` aiSummary 규칙을 실제 `NarrationText.summaryBeats`(사실 불릿 전부, 측정 불릿 우선, 최대 8개)와 일치.
- [x] README 문서 링크(SCRIPT·api·skills) 보강, 자유 음원 티켓 T-049 정정, `docs/skills` ↔ 랜딩 다운로드 동일성 검사를 `docs_sync.py`에 추가.
- [x] 랜딩 BGM 문구(Openverse 카탈로그)·테스트 수(461)·스킬 설치 안내 문구 수정.
- [x] `docs/plans/PLAN_ai_summary.md` 역사 문서 표시.
- [x] `tools/verify/docs_sync.py` docstring/CHANGELOG 정책 정리 및 최종 통과.

### 2단계 — 버그 수정 (완료)
- [x] 정적 감사: `try?` 무시, 강제 언랩, Task 캡처·취소, actor 경계, 파일 원자적 저장, 시트/상태 재진입.
- [x] 가져오기 검증을 문서 교체보다 먼저 수행(`openRoundup`·`openJSON`·`importClipboard`·`importPayload`·계획 오류 표시) → 실패 시 열린 문서 유지.
- [x] 번역 요청 세대 가드·프로젝트 교체 감지·요청 중 편집된 씬 건너뛰기, 실패 시 `translationPhase` 정리.
- [x] 음성 미리듣기 합성/중지 레이스 방지, 훅·CTA 일괄 적용 상한·자막·예상 길이 재계산.
- [x] 자동 저장 비동기 디바운스+직렬 큐+세대 무효화, flush/저장/초기화 시 대기 쓰기 소진, 명시 저장 백그라운드화·같은 프로젝트 가드·문서 전환 보호.
- [x] `ExportService`: 소유 TTS 종료, 실패/취소 부분 산출물·사이드카 정리, writer 폴링 취소/120초 제한, 임시 파일 mux 후 원자적 교체.
- [x] `TTSClient`: 중지 시 대기 요청 실패·종료 핸들러 정리, 실패한 시작 정리, 파이프/종료 세대 가드, 인코더/디코더 캐시.
- [x] `TTSService`: `/usr/bin/say` 취소·타임아웃 가능한 프로세스 실행(동시 파이프 드레인). `WhisperTranscriber` 타임아웃 경쟁 수정.
- [x] `ProjectStore` 패키지 `media/` 하위 경로 보존, `AppSettings` 손상 payload 백업, `AutosaveStore` 잠금.
- [x] 재현 가능한 버그마다 회귀 테스트 추가(`TranslationTests`, `VoicePreviewTests`, `TTSClientTests`, `ExportPipelineTests`, `AppModelDocumentTests`, `AppModelAutosaveTests`, `AppSettingsTests`, `ProjectStoreTests`, `ShortsPlanImportTests`, `TTSServiceTests`). `CallCounter`·`AsyncGate` 등 테스트 픽스처 추가.

### 3단계 — 성능 개선 (완료)
- [x] `DebugLogger.LogEntry.line` 정적 잠금 `DateFormatter` 재사용, 마스킹 `NSRegularExpression` 선컴파일.
- [x] `L10n.lookup` 번들·문자열 잠금 캐시.
- [x] `FrameComposer` 정적 `statRegex`·색공간·그라디언트 재사용.
- [x] `SubtitleRenderer` LRU 캐시(90)·폰트 캐시(64)·레이아웃 캐시(128).
- [x] `PreviewRenderer` 캐시 프레임 반환 시 타임라인 재구성 생략.
- [x] `Loudness.normalize` 임시 채널 배열 복사 제거(버퍼 제자리 정규화) + `LoudnessTests`.
- [x] 미디어·이미지·자막 캐시 크기/재사용 점검, Export 핫패스 할당 점검.

### 4단계 — 안정성 강화 (완료)
- [x] 저장/복구·가져오기 실패·번역 경쟁·음성 미리듣기·Export 취소·TTS 실패 경로 회귀 테스트 보강.
- [x] 전체 테스트 481개 실행·2 스킵·0 실패, `docs_sync.py` → `docs/source sync OK`.
- [x] `./tools/version.sh 0.8.0` → `project.yml` 0.8.0 (135), `docs/CHANGELOG.md` v0.8.0 항목, README en/ko·랜딩 v0.8.0(135)·481개 반영.
- [x] `./tools/install.sh` → `~/Applications/GadgetCut.app` 0.8.0 (135) 설치. PR 머지로 main 반영(직접 push 금지).

## 보류 (다음 릴리스 후보 · 근거)
- `AppModel`·`FrameComposer`·대형 뷰 분리, `RenderSnapshot` 도입: 광범위한 구조 변경으로 이번 릴리스의 최소 수정·회귀 보호 원칙에서 제외.
- `openProject`/`openJSON`/가져오기 파일 읽기의 비동기화: 기존 동기 API와 테스트·호출부 계약을 바꿔야 해서 보류. 명시 저장(`saveProject`)만 백그라운드로 전환했다.
- `FrameComposer` 프레임별 할당 추가 최적화, TTS 캐시·사이드카 재시작 정책, `ScriptService` 재시도/재디코드, 주기적 뷰 갱신·포매터: 측정·골든 보호 범위를 넓힌 뒤 별도 진행.
