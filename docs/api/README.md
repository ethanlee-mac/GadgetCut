# docs/api — 외부 인터페이스

GadgetCut은 자체 서버가 없다. 외부 통신은 사용자가 설정한 두 가지뿐이다.

## 1. LLM (OpenAI 호환)
- `POST {baseURL}/chat/completions`
- 인증: `Authorization: Bearer {apiKey}` (Keychain 저장)
- 모델: 사용자 설정값을 그대로 사용(기본값 `glm-5.3-flash`)
- 응답: JSON object (대본 스키마)
- 타임아웃 60s, 재시도 2회, 토큰 사용량 기록

## 2. TTS (로컬 사이드카, HTTP 아님)
- `tts.py` 프로세스와 1줄 1JSON stdin/stdout
- 명령: `synth`(합성) · `status`(상태 확인) · `bye`(종료)
- 합성 요청에는 엔진(`qwen`/`voxcpm2`), 모델 경로, 텍스트, 레퍼런스 오디오·대본, 엔진별 옵션을 함께 보냅니다.
- 네트워크 없음. 모델·목소리 파일은 로컬 경로 참조.

## 3. 미디어 다운로드
- 상품 이미지·영상 URL을 `URLSession`으로 다운로드
- `Referer` 헤더 주입(CDN 핫링크 보호 대응)
- 해시 파일명으로 프로젝트 패키지에 캐시

## 금지
- 마켓 공식 API, 스크래핑, 어필리에이트 링크 교체는 v0.1 범위 밖.
- 텔레메트리·분석 전송 없음.
