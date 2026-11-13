# CHANGELOG — GadgetCut

## 2026-11-14 — 음성 설정 상태·미리듣기 연결 (T-035)
- **다듬기 음성 탭**: `음성 합성은 아직 연결되지 않았습니다` 플레이스홀더와 비활성 테스트 버튼을 제거했다. 실제 모델·레퍼런스·venv·`tts.py`·`ref.txt` 상태와 `Qwen3-TTS 준비됨`/`폴백` 배지를 표시한다.
- **미리듣기**: `목소리 테스트`와 `선택 장면 미리듣기`가 Export와 같은 설정으로 합성·재생한다. 구성 화면의 `음성` 버튼도 연결했고, 공용 `TTSService`가 Qwen 모델을 워밍 상태로 유지한다.
- **모델 폴백 표시**: 설정한 경로에 `config.json`이 없으면 실제 사용 중인 GadgetMaker 모델 경로를 `폴백` 배지와 함께 보여준다. 설정 화면도 같은 안내를 표시한다.
- **모델 검사 강화**: `config.json`뿐 아니라 weights와 `speech_tokenizer`까지 확인하고, venv는 `bin/python` 실행 권한으로 판정한다.
- **문구 수정**: 설정의 오래된 `목표 RTF ≤ 0.3` 안내를 현재 목표 `≤ 0.8`로 갱신했다.
- 검증: `TTSServiceTests` 3 추가, 전체 77개 중 76 통과(1 skip, 29.0s). 실앱에서 목소리 테스트(Qwen 2.2s)·구성 장면 미리듣기(Qwen 10.2s) 재생과 로그 확인.

## 2026-11-14 — SRT·설명란·썸네일 Export (T-034)
- **함께 내보내기**: 다듬기 I/O 탭에 `자막 SRT` / `설명란 텍스트` / `썸네일 PNG` 토글 추가(기본 모두 켜짐). 영상과 같은 폴더에 저장한다.
- **SRT**: 내레이션 장면만 사용하고 인트로/아웃트로 카드는 제외해 화면 자막과 일치시킨다. 타임코드는 `HH:MM:SS,mmm`.
- **설명란 TXT**: 영상 제목, 가격, 마켓, 상품 설명(최대 600자), 구매 링크(어필리에이트 → 원본 → URL 순), 브랜드 해시태그를 담는다.
- **썸네일 PNG**: Export 비율별로 훅 장면을 1920×1080 / 1080×1920 PNG로 렌더한다.
- **완료 시트**: 영상·SRT·TXT·PNG를 아이콘과 파일 종류로 함께 나열하고 `Finder에서 보기`가 전체 파일을 선택한다.
- **설정 호환**: `AppSettings`에 커스텀 디코더를 넣어 새 키가 없는 기존 저장값이 기본값으로 전체 초기화되지 않게 했다.
- 검증: `ExportExtrasTests` 5 + `AppSettingsTests` 2 + 단일 비율 E2E(sidecar 3개·SRT 타임코드·TXT 링크·PNG 해상도) 통과. 전체 74개 중 73 통과(1 skip, 29.4s). 실앱 9장면 16:9 Export 완료(96.1s, MP4 54.3MB + SRT 1.1KB + TXT 1.6KB + PNG 803KB).

## 2026-11-14 — 로컬 대본 폴백 품질 + TTS 목표 조정 (T-027, T-033)
- **로컬 대본(T-033)**: `NarrationText`가 설명(description) 산문의 첫 문장을 장면 대사로 쓰고, 설명이 없을 때만 feature 스펙을 사용한다. 마켓 feature 덤프(`인증서CE 인증서고농도…`)가 그대로 낭독되던 문제를 해결. 80자 장면 상한은 쉼표(절) → 공백 순서로 자른다.
- **가격 장면 제목**: `shortTitle`이 긴 마켓 제목을 첫 쉼표 구간(최대 60자)으로 줄인다. 예: `ASOMETECH 충전 스테이션, 지금 USD 46.10예요`.
- **TTS 목표(T-027)**: RTF 목표를 0.3 → **0.8**로 조정. 1.7B bf16 실측(워밍업 이후 0.59~0.81)에 맞춘 현실화이며, 1.0 ceiling은 유지. 0.6B/4-bit A/B는 별도 승인 시 진행.
- 검증: `NarrationTextTests` 6개 통과. 전체 67개 중 66 통과(1 skip) / 28.9초. 실앱 대본 생성으로 6장면 확인.

## 2026-11-14 — 단일 비율 Export (T-032)
- **비율 선택**: 다듬기 우측 인스펙터 하단에 `현재` / `16:9` / `9:16` / `둘 다` 선택 추가. 기본 `현재`는 미리보기 비율만 렌더한다.
- **ExportService**: `aspects` 파라미터로 요청 비율만 순차 렌더. 기존 `둘 다`는 16:9 → 9:16 순서를 유지한다. 단일 비율은 프레임 진행 메시지·HUD 요약·완료 시트 문구도 해당 비율만 표시한다.
- **효과**: 103초 타임라인 기준 16:9만 Export하면 기존 2비율(~4.5분) 대비 약 절반(~2.1분 + TTS)으로 줄어든다.
- 검증: `ExportAspectChoiceTests` 2 + 실제 9:16 단일 Export E2E(1개 파일·169 파일 없음·1080×1920) 통과. 전체 61개(1 skip) / 28.9초.

## 2026-11-13 — P1.3 자동 저장·복구
- **자동 저장(T-029)**: 프로젝트 편집 후 1.5초 디바운스로 `~/Library/Application Support/GadgetCut/autosave/project.json`에 스냅샷 저장. 미디어는 공유 캐시를 참조해 패키지를 복사하지 않는다.
- **복구**: 앱 실행 시 마지막 스냅샷이 있으면 `compose` 단계로 복원하고 첫 장면·비율을 되살린다. `닫기`(resetToEmpty)는 스냅샷도 삭제한다.
- 장면이 없는 가져오기 직후 상태는 저장하지 않는다(빈 프로젝트로 정상 스냅샷을 덮어쓰지 않기 위해). 대본 생성 후 6장면부터 저장.
- 검증: `AutosaveStoreTests` 4 + `AppModelAutosaveTests` 2. 실앱에서 샘플 → 대본 6장면 → 14KB 저장 → 종료/재실행 → 6장면 복원 로그 확인.
- **Export HUD 진행 표시(T-030)**: 현재 비율(`16:9 (1/2)` / `9:16 (2/2)`)과 순차 순서(`16:9 → 9:16`)를 표시하고, 프레임 단계에서 남은 시간을 추정한다. 103초 타임라인 16:9 3,102프레임 128.6초(24.1fps) 기준 HUD 50%에서 약 4:50 표시, 취소 정상.
- **Export 취소 크래시 수정(T-031)**: 취소 직후 `exportPhase = .idle`이 되면 HUD 페이드아웃 중 빈 키(`""`)로 `L10n.string`이 assertionFailure(SIGTRAP)를 일으켰다. `L10n.string`이 빈 키를 "메시지 없음"으로 반환하도록 수정. Export 시작 → 취소 → 프로세스 유지·크래시 리포트 없음 확인.
- 테스트 58개(1 skip) / 25.1초 통과.

## 2026-11-13 — P1.2 크래시 수정 · Golden frames
- **macOS 26 CoreText 동시 그리기 크래시 수정**: 긴 Export 중 프리뷰와 Export가 동시에 AppKit 텍스트를 그리면 `TAttributes::ApplyFont`에서 "attempt to insert nil object"로 SIGABRT. 1080p 2스레드 스트레스로 재현(1초 내), 단일 스레드는 12,000프레임 안정.
- `RenderGate`(NSRecursiveLock)로 `FrameComposer.render`·`SubtitleRenderer.render`를 직렬화. Export 시작 시 재생 정지, Export 중 프리뷰 비활성, 프리뷰 프레임 캐시로 불필요한 재렌더 제거.
- 검증: 20초 타임라인 Export + 프리뷰 557프레임 동시 실행 → 16:9/9:16 2개 완료, 크래시 없음. `GADGETCUT_STRESS=1` opt-in 테스트로 재현 경로 유지.
- **Golden frame 픽셀 diff 도입(T-026)**: hook/feature/price/cta × 16:9/9:16 8장을 540p로 고정. MAE < 1.0, 변경 픽셀 < 0.5% 허용. 골든 없으면 생성 후 1회 실패하는 워크플로.
- 정적 텍스트(브랜드·배지·가격 필·타이틀 피트·카운터) 레이아웃을 프레임 간 캐시. 1,500프레임 Export에서 같은 폰트/줄바꿈 계산을 반복하지 않으며, Golden 8장으로 시각 불변 확인.
- 테스트 51개(1 skip) / 21.7초 통과. 신규: RenderGate 직렬화·재진입, Golden 8장, Export+프리뷰 동시성 스트레스(opt-in).
- perf/cache 영향: Export 중 프리뷰 렌더 제거로 메인 스레드 경합 없음. 프리뷰는 동일 프레임 재사용. Export 속도 변화 없음(16:9 23.3fps, 9:16 20.7fps).

## 2026-11-13 — P1.1 영상 프리뷰·트림
- 미리보기가 영상 장면을 실제 소스 프레임으로 재생. `PreviewRenderer`가 `FrameComposer`/`VideoSource`를 유지해 30fps 재생 틱마다 처음부터 재디코딩하지 않는다.
- `VideoSource`에 후진 스크럽·큰 점프 시 리더 재시작 seek 추가. 540p 60프레임 0.47초(128.8fps, debug) — 30fps 예산 여유.
- 장면별 `mediaStart` 트림: 인스펙터에서 0.1초 스텝·처음으로, 소스 길이로 클램프. 기존 프로젝트는 `mediaStart` 없이 디코드.
- 테스트 47개(신규 11): 컬러 영상 트림·후진 seek·프리뷰 프레임 색·540p 프레임 예산, 발음 사전 회귀.
- perf/cache 영향: 미리보기 540p 128.8fps, 프리뷰와 Export가 동일한 프레임·트림 경로 사용.

## 2026-11-13 — P1 v0.1 앱 구현
- XcodeGen 스캐폴드(`project.yml`), 앱 아이콘, en/ko `Localizable.strings` 420키, DebugPanel(Cmd+Shift+D), `build_and_run.sh`(`~/Applications` 설치).
- 파이프라인 연결: Pick JSON v2 가져오기 → 검사(차단/경고) → 미디어 다운로드·캐시·프로브 → 대본(LLM/로컬 폴백) → Qwen3-TTS(문장 캐시·`say` 폴백) → 타임라인 → 프리뷰/Export.
- 장면 편집: 순서·길이(±0.1s/자동 맞춤)·미디어 교체·복제·삭제·종류/모션/전환. 자막 인스펙터: 외곽선 두께·테두리 여백·잉크 경계 정렬·16:9/9:16 위치 독립 저장·Safe Zone 스냅.
- 인트로/아웃트로 카드, BGM 루프·페이드·내레이션 12dB 덕킹, -14 LUFS/true peak -1.5dBTP.
- Export: 16:9/9:16 1080p30 H.264/AAC, 진행률·취소·Finder. 실측 49.97초 영상 16:9 64.4초(23.3fps), 9:16 72.5초(20.7fps).
- 프로젝트 저장/열기, 설정(Keychain API 키·LLM/TTS 연결 테스트·경로 자동 탐색), 에러 코드 `E-MAC-*` + en/ko 메시지.
- 테스트 36개 / 17.1초 통과. 실제 Export E2E가 양 비율 해상도·길이·비디오/오디오 트랙을 검증.
- 알려진 한계: Golden 픽셀 diff 미도입 → T-026. TTS RTF 0.6~0.97(목표 0.3 초과, 1.0 미만) → T-027.
- perf/cache 영향: Export 50초 영상 64~73초, TTS RTF 0.6~0.97, 문장 캐시 적중 시 즉시 재생. 앱 상주 메모리 212MB(예산 300MB 이내).

## 2026-11-13 — P0.5 목업 승인 (`design-editor-v1`)
- L2 목업 3화면 + 인덱스 승인: `docs/mockups/editor/{index,01-import,02-compose,03-finish}.html` (1280×800, dark, en/ko, 오프라인).
- 03 자막 인스펙터를 미리보기·위치·테두리 여백·잉크 규칙으로 정리. 전역 스타일(크기/외곽선/그림자/폭/줄간격)은 하단 패널로 이동해 800 높이 클리핑 제거.
- 03 빈/로딩/오류 상태 정리: 오류는 TTS 모델 누락 1건으로 통일하고 타임라인·자막 설정 보존을 명시. Export 버튼은 비-default 상태에서 비활성.
- 03 9:16 인스펙터 미리보기 잘림 제거(2줄 줄바꿈), 16:9/9:16 위치·여백 별도 저장 확인.
- 01/02 상태 크롬 정리: empty/loading/error에서 장면 수·푸터·CTA 비활성, 4×16:9 미디어 그리드.
- 캡처 하네스 `_shot.html`(1280×800 iframe) + 22장 로컬 스크린샷. PNG는 gitignore, HTML이 정본.
- 승인 태그: `design-editor-v1`. 다음: P1 Xcode 스캐폴드(T-010).
- perf/cache 영향: 없음 (목업·문서).

## 2026-11-13 — P0 승인 · 자막 디자인 계약 갱신
- **P0 사용자 판정 통과**: 목소리·리듬·9:16 자막 적정. 16:9 자막은 테두리-글씨 여백과 상단 치우친 위치를 앱에서 조절하도록 요청.
- `DESIGN.md` §5.1~5.2 추가: 자막 위치 기준을 블록 중심으로 정의, 16:9 기본 y=0.84(하단), 9:16은 승인값 y=0.76 유지.
- 자막 조절 항목 추가: **외곽선 두께 0~16px**, **테두리 여백 0~12px(기본 4px)**, 비율별 위치 저장, 프리뷰 드래그·중앙/Safe Zone 스냅.
- 렌더 규칙: 폰트 라인 박스 대신 글리프 잉크 경계 기준 상하 대칭 배치 → “상단 치우침” 제거.
- P0.5 목업 인스펙터에 동일 컨트롤을 노출하기로 결정.
- perf/cache 영향: 없음 (문서·디자인 계약).

## 2026-11-13 — P0 검증 (렌더·TTS)
- 샘플 AliExpress JSON으로 25.57초 증명 영상 2편 제작: 16:9 1920×1080, 9:16 1080×1920, 30fps, H.264/AAC. 상품 영상 B-roll 3장면 포함.
- 렌더 성능: 16:9 767프레임 28.3초(27.1fps), 9:16 29.8초(25.7fps). 피크 RSS 185MB / 207MB (예산 1.5GB 이내).
- 영상 B-roll: AVAssetReader 순차 디코딩. 프레임별 autoreleasepool로 누수 제거(수정 전 1.9GB → 185MB).
- TTS: Qwen3-TTS 1.7B + 기존 ref 5문장. 오디오 25.56초 / 합성 21.07초 / **RTF 0.824** (목표 0.3 초과 WARN).
- 오디오: 2패스 loudnorm → 최종 **-14.78 LUFS**, true peak -4.46 dBTP, AAC 48kHz stereo 192kbps.
- 자막: 외곽선/채움 2패스로 가독성 수정, 긴 문장 균형 줄바꿈, 장면 크로스페이드 중 자막 겹침 제거.
- 렌더러 버그 수정: CVPixelBuffer 상하 반전, 전역 알파가 AppKit 그리기에 무시되는 문제(투명도 레이어).
- 9:16 레이아웃: 가격 pill과 상품 이미지 겹침 제거, 세로 프리셋 조정.
- Whisper 역전사로 발음 확인: 숫자·가격·PD 3.1 정상, “가젯”→“과제” 오인식 → 발음 사전 필요.
- 데이터 품질 확인: 이미지 8장 중 5장이 220×220 썸네일, images[2]는 다른 상품(UGREEN) 이미지.
- 도구: `tools/verify/tts_batch.py`, `build_manifest.py`, `mux_audio.py`, `tools/renderlab` 추가.
- 결과물: `~/Movies/GadgetCut/p0-20261113-169.mp4`, `p0-20261113-916.mp4`.
- perf/cache 영향: 렌더 피크 207MB, TTS RTF 0.824 (추가 최적화 필요).

## 2026-11-13 — 계획 착수 (문서)
- 신규 macOS 프로젝트 GadgetCut 착수. 이전 GiftToMe/GadgetMaker와 분리.
- 제품 정의: 상품 JSON → 대본 → 로컬 TTS → 자막 → 16:9/9:16 영상.
- 문서: PRD, PLAN v0.1, DESIGN(custom 다크 프로), TODO, README en/ko.
- 결정: 단일 상품 MVP, 기존 Qwen3-TTS 1.7B + 목소리 ref 재사용, 미리보기=Export 동일 프레임 렌더러.
- 자산: macOS 26 Liquid Glass 아이콘을 `GadgetCut/Assets.xcassets/AppIcon.appiconset`에 배치.
- 번들 ID `com.borasarang.GadgetCut`, 최소 macOS 26.0, 배포는 GitHub Releases/DMG만.
- 에러 코드 `E-MAC-*` 8종 + en/ko 메시지 추가.
- perf/cache 영향: 없음 (문서·자산만).
