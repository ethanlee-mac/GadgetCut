# AGENTS.local.md — GadgetCut
> 위치: `/Users/lee/Documents/Apps/GadgetCut/AGENTS.local.md`
> 공통 가이드는 재작성 금지. 이 프로젝트에서 달라지는 점만 기록한다.

## 1. 프로젝트 정보
- **프로젝트 경로**: `/Users/lee/Documents/Apps/GadgetCut`
- **프로젝트명**: GadgetCut
- **플랫폼**: macos
- **기술 스택**: SwiftUI + AVFoundation(Composition/Core Animation) + 로컬 TTS 사이드카(Qwen3-TTS 1.7B / MLX-Audio) + OpenAI 호환 LLM. **웹·서버 없음**
- **선정 이유**: 상품 JSON → 대본 → 음성 → 자막 → 영상 파이프라인을 맥 네이티브에서 완결하고, 미리보기와 Export가 같은 컴포지션을 쓰도록 하기 위해
- **design_profile**: `custom` — 다크 프로 편집 UI. 설정·디버그·시스템 다이얼로그만 native
- **배포 채널**: GitHub Releases + Developer ID 서명/공증 DMG. **모든 앱 스토어 배포 금지** (`rules/hard.md` §11)
- **로컬 설치 위치**: `~/Applications/GadgetCut.app` 한 곳. `/Applications`(시스템 전역)에 설치하지 않는다 — `rules/downloads.md` §6·`rules/hard.md` §2. 빌드·설치는 `./tools/install.sh`.
- **라이선스**: MIT + 무료
- **지원 언어**: en(기본) + ko — 앱 UI·README 동일 (`rules/i18n.md`)
- **작업 모드 기본값**: 정식

## 2. 번들ID / 앱 ID
- macOS bundleIdentifier: `com.borasarang.GadgetCut` (변경 시 파괴적 변경 가드 적용)
- 최소 버전: macOS 26.0 (Liquid Glass 아이콘·UI)
- 개발팀: `6GPJQ7BQC9` (QuickSub/QuickTalk와 동일)

## 2-1. 버전 관리
- **정본은 `project.yml`**: `MARKETING_VERSION`(SemVer) + `CURRENT_PROJECT_VERSION`(빌드). `GadgetCut.xcodeproj/project.pbxproj`는 xcodegen 생성물이므로 직접 고치지 않는다.
- **변경은 `./tools/version.sh`로만**: `./tools/version.sh 0.2.0`, `./tools/version.sh patch|minor|major`, `./tools/version.sh --build-only`. 스크립트가 `xcodegen generate`까지 실행한다.
- **규칙**: 사용자에게 보이는 변경을 마무리할 때 버전을 올리고 `docs/CHANGELOG.md`에 같은 버전 헤더(`## YYYY-MM-DD — vX.Y.Z`)를 남긴다. 커밋만 쌓고 버전을 방치하지 않는다.
- 릴리스 채널은 GitHub Releases + Developer ID 서명/공증 DMG만 사용한다(스토어 금지).

## 3. 성능 예산 Override
- Cold Start ≤1.5s, idle 메모리 ≤300MB, UI 60fps 유지
- 미리보기: 540p 프록시 30fps / Export: 1080p30
- **렌더 피크 메모리 ≤1.5GB** (기본 300MB override — 영상 합성 특성). 초과 시 `[PERF]` WARN
- 60초 영상 Export ≤2× 길이(120초). 초과 시 `[PERF]` 기록
- TTS RTF(실시간 배율) ≤0.8 목표(2026-11-14 조정, 구 0.3), 1.0 초과 시 문장 분할·캐시 재검토
  - 1.7B bf16 MLX 모델의 실측 워밍업 이후 0.59~0.81. 0.3은 약 2× 가속이 필요해 품질 리스크가 커서 목표를 현실화했다.
  - **2026-12-13 재실측**: 같은 모델·같은 맥에서 steady RTF 1.03~1.05(긴 문단), 1.37~1.89(짧은 문장). batch/병렬 모두 이득 없음. 0.59~0.81은 재현되지 않았다 → `docs/analysis/TTS_RTF_2026-12-13.md`. 목표 0.8 유지하되 판정은 steady 로그로만 한다.
  - 0.6B/4-bit 모델 A/B 스파이크는 별도 승인 시에만 진행(선택 실험).

## 4. 프로젝트 특화 예외 규칙
- **외부 바이너리·모델은 번들에 넣지 않는다**: ffmpeg, Python venv, Qwen3-TTS 모델, Ollama. 자동 탐색 + 설정에서 수동 지정.
- **모델은 참조만**: `~/Documents/Files/Qwen3-TTS-12Hz-1.7B-Base-bf16`(3.6GB)는 읽기 전용. 복사·이동·삭제 금지.
- **TTS venv는 앱 소유**: `~/Library/Application Support/GadgetCut/tts/venv`. 다른 앱의 venv·모델·레퍼런스를 참조하지 않는다.
- **목소리 레퍼런스도 앱 소유**: `~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav`+`ref.txt`. 설정 > 음성에서 3~20초(권장 5~15초)를 직접 녹음·재생·교체한다. 이 폴더가 유일한 원본이며 외부에서 복사하지 않는다.
- **입력은 Pick JSON v2만**: v0.1에서 마켓 스크래핑·공식 API·어필리에이트 교체를 하지 않는다. 링크 자동 추출은 P3.
- **BGM은 사용자 파일만**: 번들 음악·스톡 음악 배포 금지(라이선스).
- **출력 기본 경로**: `~/Movies/GadgetCut/`. 덮어쓰기 전 확인.
- **API 키**: Keychain 저장. 로그·DebugPanel 마스킹 [HARD].
- **이전 시도 금지사항**: 웹+맥 모노레포, 마켓 API, 어필리에이트 교체, 발행 파이프라인, 720p/24fps 정적 슬라이드 템플릿을 다시 넣지 않는다.

## 5. 디자인 토큰·목업
- custom 프로필. 색·타이포·간격·자막 프리셋은 `docs/DESIGN.md`에 정의.
- **신규 화면·리디자인은 HTML L2 목업 승인 후 구현**한다 (`rules/design/mockup.md`).
  - 위치: `docs/mockups/{feature}/{NN}-{screen}.html`, 목록: `index.html`
  - macOS 뷰포트 1280×800, en/ko·dark·상태 파라미터 포함, 오프라인 동작
  - 승인 시 `status: approved` + git tag `design-{feature}-v1`

- **세션 모드**: 파일 모드 — 재개 포인터는 `.agent/SESSION.md`
