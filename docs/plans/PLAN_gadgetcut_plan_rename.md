# PLAN — 기존 용어 제거 및 gadgetcut_plan 스킬 포함

- **변경 1줄:** 프로젝트 전반의 기존 명칭을 `gadgetcut_plan` 스킬 명칭으로 교체하고, 새 스킬 원본 `gadgetcut_plan.md` 한 파일을 프로젝트에 포함한다.
- **영향:**
  - 참조 지점: `GadgetCut/App/AppModel.swift`, `GadgetCut/Views/{ImportView,FinishView,ThumbnailStudioView}.swift`, `GadgetCut/Resources/{en,ko}.lproj/Localizable.strings`, `GadgetCutTests/ShortsPlanImportTests.swift`, `GadgetCutTests/Fixtures/GadgetcutPlan/`, `GadgetCut.xcodeproj/project.pbxproj`, `docs/landing/index.html`, `docs/landing/downloads/`, `README*.md`, `docs/*.md`, `error_message_*.json`, `.agent/*`.
  - 규칙·수치 정본: `docs/skills/gadgetcut_plan.md`(스킬 본문), `project.yml`(버전 정본).
  - 예외 조항: 렌더러·TTS·자막·BGM·Export 동작 변경 없음. 기존 프로젝트·`shorts_plan.json` 스키마 호환 유지. 기존 `AGENTS.local.md` 수정 보존.
- **[NEXT]** 완료 — 단일 스킬 파일 `docs/skills/gadgetcut_plan.md`와 랜딩 다운로드 `docs/landing/downloads/gadgetcut_plan.md`로 정리하고 검증한다.
