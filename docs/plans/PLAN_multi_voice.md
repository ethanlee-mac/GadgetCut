# PLAN — 다중 목소리 등록·프로젝트별 선택

- 변경 1줄: 앱 전역 목소리 보관함(`AppSettings.voiceProfiles`)과 프로젝트별 선택(`Project.voiceProfileID`)을 추가하고, TTS 구성이 선택된 프로필 경로를 해석하도록 바꾼다.
- 영향 3줄:
  - 참조 지점: `VoiceProfile`(Project.swift), `AppSettings` 마이그레이션, `TTSService.configuration`, `AppModel.voiceConfiguration`, `ExportService`/`ExportCoordinator`, 설정 > 음성 UI, Compose 인스펙터.
  - 정본 위치: 설계·상태는 `.agent/SESSION.md`, 사용자 규칙은 `AGENTS.global.md` §2(턴 유지·실기 판정 사용자).
  - 예외 조항: 기존 단일 `voice-ref/ref.wav`는 복사 없이 기본 프로필로 참조(파일 보존), 삭제는 앱 소유 `voices/{id}` 폴더만.
- [NEXT] `VoiceProfile`에 source/sourceName/updatedAt 추가 + `Project.voiceProfileID` 교체.

## 작업 순서
1. 모델: `VoiceProfile` 확장, `Project.voiceProfileID`, `AppSettings.voiceProfiles`/`activeVoiceProfileID` + 디코딩 마이그레이션.
2. TTS: `configuration(..., voiceProfileID:)` 경로 해석, 호출부(미리보기·내보내기·Finish) 연결.
3. 저장소: `VoiceProfileStore`(폴더 생성·삭제·가져오기) 추가.
4. UI: 설정 목록(선택·이름변경·삭제·미리듣기·추가/가져오기/녹음), Compose 목소리 피커, en/ko 문자열.
5. 테스트·빌드·설치 후 사용자 실기 확인.
