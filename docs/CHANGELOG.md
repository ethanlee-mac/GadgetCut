# CHANGELOG — GadgetCut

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
