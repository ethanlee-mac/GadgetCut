# PLAN — v0.8.1 안정성·성능·검증 개선

- **변경 1줄:** v0.8.0 보류 항목 중 코드 수준 개선(복구·비동기 IO·성능·검증)을 4단계로 구현하고 테스트·문서·버전을 갱신한다.
- **영향:**
  - 참조 지점: `GadgetCut/Services/**`, `GadgetCut/App/AppModel.swift`, `GadgetCut/Views/**`, `GadgetCutTests/**`, `tools/verify/docs_sync.py`, `docs/**`, `README*.md`, `docs/landing/index.html`, `project.yml`.
  - 규칙·수치 정본: `AGENTS.local.md`(성능 예산·배포/설치·외부 엔진 비번들·Qwen3-TTS 단일), `docs/plans/PLAN_refactor_v080.md` 보류 항목, `docs/analysis/TTS_RTF_2026-12-13.md`, `project.yml`(버전 정본).
  - 예외 조항: Apple Developer Program 가입·공증·스토어 배포·서명 방식 변경은 범위에서 제외(현행 Apple Development 서명 유지). Pick JSON v2/`shorts_plan.json` 계약·기존 프로젝트 호환·미리보기=Export 렌더 일관성 유지. main 직접 push 금지, 버전 변경은 `./tools/version.sh`, 앱 설치는 `~/Applications/GadgetCut.app`만.
- **[NEXT] 1개:** 모든 구현·검증·문서·버전 갱신 완료 — 브랜치 커밋·PR 검토 대기.

## 1단계 — 안정성·복구
- [x] TTS 사이드카 상태 감지·재시작 정책: 요청 타임아웃/프로세스 종료/파이프 단절 시 백오프 재시작, 진행 중 대기자 실패 정리, 로그 마스킹 유지(`TTSClient`/`TTSService` + 단위 테스트).
- [x] Export 시작 전 디스크 여유 공간 사전 점검: 예상 필요량 미달 시 시작 전 명확한 오류(부분 산출물 없음), en/ko 문구(`ExportService` + 테스트).
- [x] 네트워크 호출 회복력 점검: Openverse/LLM 타임아웃·재시도·취소 일관성 확인 및 부족분 보완 + 테스트.
- [x] TTS RTF `cold`/`steady` 로그 구분 확인 및 steady 1.0 초과 경고 유지(분석 문서 조치 반영 확인).

## 2단계 — 비동기·성능
- [x] 프로젝트 열기/JSON 가져오기 파일 IO를 오프 메인으로 전환(공개 API 계약 유지, 같은 프로젝트 가드·문서 전환 보호는 `saveProject` 패턴 재사용) + 테스트.
- [x] `FrameComposer` 프레임별 할당 점검·개선(정적 폰트/경로/문자열 캐시, 루프 내 임시 배열 제거), 골든 테스트로 픽셀 동일성 보호.
- [x] 주기적 뷰 갱신·포매터 캐시 점검(DateFormatter/NumberFormatter 등 잠금 재사용).
- [x] `ScriptService` 재시도/재디코드 경로 점검 및 저위험 보완(타임아웃 120s/240s·최대 2회 시도 문서와 일치 유지).

## 3단계 — 검증·문서 동기화
- [x] `docs_sync.py` 범위 확대: `DESIGN.md` 색 토큰 ↔ `Theme.swift` 값 일치 등 안정적으로 자동 검증 가능한 항목 추가.
- [x] 미리보기=Export 일관성 골든/스냅샷 테스트 확대: 16:9·9:16 대표 프레임(자막 위치/챕터 레일/전환/인트로·아웃트로).
- [x] Export 취소 시점별 부분 산출물 정리 테스트 보강.

## 4단계 — 최종 검증·문서·버전
- [x] 전체 `xcodebuild test` 0 실패, `python3 tools/verify/docs_sync.py` OK.
- [x] `./tools/version.sh 0.8.1`(build 138) + `docs/CHANGELOG.md` v0.8.1 항목, README en/ko·랜딩·TODO·PLAN 체크 갱신.
- [x] `./tools/install.sh` → `~/Applications/GadgetCut.app` 0.8.1 (138).
- [x] 브랜치 커밋·PR 절차 준수(직접 push 금지).

## 검증 기록 (2026-12-29)
- 전체 `xcodebuild test`: **498개 실행 · 2개 스킵 · 0 실패** (`/tmp/gc-full-test.log`).
- `python3 tools/verify/docs_sync.py`: `docs/source sync OK`.
- 신규 골든: `GadgetCutTests/Golden/parity-{subtitle,transition}-{169,916}.png` 4장.
- 버전: `project.yml` 0.8.1 (build 138) — `./tools/version.sh 0.8.1`이 git 커밋 수(138) 기준으로 빌드 번호를 산정.
- 설치: `./tools/install.sh` → `~/Applications/GadgetCut.app` (0.8.1 / 138).
- 범위 제외: Apple Developer Program 가입·공증·스토어 배포·서명 방식 변경.
