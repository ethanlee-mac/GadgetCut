# CHANGELOG — GadgetCut

## 2026-11-13 — 계획 착수 (문서)
- 신규 macOS 프로젝트 GadgetCut 착수. 이전 GiftToMe/GadgetMaker와 분리.
- 제품 정의: 상품 JSON → 대본 → 로컬 TTS → 자막 → 16:9/9:16 영상.
- 문서: PRD, PLAN v0.1, DESIGN(custom 다크 프로), TODO, README en/ko.
- 결정: 단일 상품 MVP, 기존 Qwen3-TTS 1.7B + 목소리 ref 재사용, 미리보기=Export 동일 프레임 렌더러.
- 자산: macOS 26 Liquid Glass 아이콘을 `GadgetCut/Assets.xcassets/AppIcon.appiconset`에 배치.
- 번들 ID `com.borasarang.GadgetCut`, 최소 macOS 26.0, 배포는 GitHub Releases/DMG만.
- 에러 코드 `E-MAC-*` 8종 + en/ko 메시지 추가.
- perf/cache 영향: 없음 (문서·자산만).
