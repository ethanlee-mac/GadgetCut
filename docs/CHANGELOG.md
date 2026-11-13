# CHANGELOG — GadgetCut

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
