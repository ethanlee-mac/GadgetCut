# PLAN — v0.8.0 대량 리팩토링 (문서 동기화 → 버그 → 성능 → 안정성)

- **변경 1줄:** 문서·전체 소스의 불일치를 먼저 0건으로 맞춘 뒤, 버그·성능·안정성 순으로 감사→수정→검증을 4단계로 진행한다.
- **영향:**
  - 참조 지점: `README*.md`, `docs/*.md`, `docs/landing/**`, `GadgetCut/**`, `GadgetCutTests/**`, `tools/**`, `project.yml`.
  - 규칙·수치 정본: `AGENTS.local.md`(성능 예산·배포/설치 규칙), `docs/PRD.md`·`docs/DESIGN.md`·`docs/IMPORT.md`·`docs/SCRIPT.md`, `project.yml`(버전 정본), `docs/TODO.md`·`docs/CHANGELOG.md`. 현재 기준선: v0.7.5(130), 테스트 461개(2 스킵, 0 실패).
  - 예외 조항: 기능·UI·Pick JSON v2/`shorts_plan.json` 계약·기존 프로젝트 호환을 깨지 않는다. Export/TTS/렌더 경로 변경은 회귀 테스트로 보호한다. main 직접 push 금지, 버전 변경은 `./tools/version.sh`만 사용, 앱 설치는 `~/Applications/GadgetCut.app`만.

## 단계별 실행 백로그

### 1단계 — 문서 ↔ 전체 소스 동기화 (진행 중)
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

### 2단계 — 버그 수정
- [ ] 정적 감사: `try?` 무시, 강제 언랩, Task 캡처·취소, actor 경계, 파일 원자적 저장, 시트/상태 재진입.
- [ ] 재현 가능한 버그만 최소 수정 + 회귀 테스트 추가.

### 3단계 — 성능 개선
- [ ] 반복 비용 제거: `DebugLogger.LogEntry.line` DateFormatter 매번 생성, `L10n.string` 번들 lookup 캐시 등 측정 가능한 저위험 항목.
- [ ] 미디어·이미지·자막 캐시 크기/재사용 점검, Export 핫패스 할당 점검.

### 4단계 — 안정성 강화
- [ ] 저장/복구·Export 취소·TTS 실패·네트워크 오류 경로 회귀 테스트 보강.
- [ ] 전체 테스트·빌드·설치(`~/Applications/GadgetCut.app`)·버전 범프(v0.8.0)·CHANGELOG·릴리스 문서 최종 검증.
