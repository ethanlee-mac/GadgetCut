# TODO — GadgetCut
> PLAN: `docs/plans/PLAN_v0.1_macos.md` | 상태 범례: `[ ]` 대기 · `[~]` 진행 · `[x]` 완료 · `[!]` 차단

## P0 — 증명 영상 (게이트)
- [ ] **T-001** 렌더 랩: 샘플 JSON → FrameComposer → 30초 16:9 mp4
- [ ] **T-002** TTS 연결: 10문장 합성, RTF·발음·메모리 측정
- [ ] **T-003** 스타일: 자막 3종·Safe Zone·9:16 프리셋
- [ ] **T-004** 사용자 판정 (“쓸 만하다” 승인)

## P0.5 — UI 목업 (승인 게이트)
- [ ] **T-005** `docs/mockups/editor/index.html` + 01-import / 02-compose / 03-finish L2 목업
- [ ] **T-006** 오프라인 실행·스크린샷 전달 (1280×800, en/ko, dark, empty/error)
- [ ] **T-007** 리뷰 1라운드 + `design-editor-v1` 태그

## P1 — v0.1
- [ ] **T-010** Xcode 스캐폴드, 아이콘, String Catalog, DebugPanel, `build_and_run.sh`
- [ ] **T-011** 모델·프로젝트 패키지·저장/열기
- [ ] **T-012** Pick JSON 가져오기 + 미디어 다운로드/캐시/프로브
- [ ] **T-013** ScriptService + 프롬프트 3종 + JSON 검증
- [ ] **T-014** TTSService + 목소리 프로필 + 캐시 + 폴백
- [ ] **T-015** TimelineBuilder + 씬 길이/타임코드
- [ ] **T-016** FrameComposer + PreviewEngine
- [ ] **T-017** 장면 편집(순서/길이/미디어 교체/트림)
- [ ] **T-018** 자막 인스펙터 + 프리뷰 드래그 + 비율별 저장
- [ ] **T-019** 인트로/아웃트로 + BGM + 덕킹/라우드니스
- [ ] **T-020** ExportService 16:9/9:16 + 진행/취소/Finder
- [ ] **T-021** 설정 + Keychain + LLM/TTS 연결 테스트
- [ ] **T-022** i18n en/ko + 에러 메시지 JSON
- [ ] **T-023** 테스트: unit/golden/smoke
- [ ] **T-024** 문서·CHANGELOG·session·DoD

## P2 — v0.2
- [ ] 다중 상품 Top N 조립
- [ ] 스타일 프리셋 저장/공유
- [ ] 단어 단위 자막
- [ ] SRT/썸네일/설명란(어필 고지 포함) Export
- [ ] 배치 큐
- [ ] 상품 영상 자동 B-roll

## P3
- [ ] 앱 내 URL 직접 추출(WKWebView+JS)
- [ ] YouTube 메타데이터/업로드
- [ ] 번역·더빙
- [ ] 스톡 음악

## 차단·메모
- (없음)
