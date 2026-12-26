# docs/api — 외부 인터페이스

GadgetCut은 자체 서버가 없다. 외부 통신은 아래 인터페이스로 한정된다.

## 1. LLM (OpenAI 호환)
- `POST {baseURL}/chat/completions`
- 인증: `Authorization: Bearer {apiKey}` (Keychain 저장)
- 모델: 사용자 설정값을 그대로 사용(기본값 `glm-5.3-flash`)
- 응답: JSON object (대본 스키마)
- 타임아웃: 요청 120s · 리소스 240s. 생성은 최대 2회 시도(실패 시 0.9초 뒤 재시도, 타임아웃은 즉시 중단)하며 토큰 사용량을 기록한다.

## 2. TTS (로컬 사이드카, HTTP 아님)
- `tts.py` 프로세스와 1줄 1JSON stdin/stdout
- 명령: `synth`(합성) · `status`(상태 확인) · `bye`(종료)
- 합성 요청에는 엔진(`qwen`), 모델 경로, 텍스트, `refAudio`·`refText`, Qwen 샘플링 옵션(`temperature`·`topP`·`topK`·`repetitionPenalty`·`maxTokens`)을 함께 보냅니다.
- 네트워크 없음. 모델·목소리 파일은 로컬 경로 참조.

## 3. 미디어 다운로드
- 상품 이미지·영상 URL을 `URLSession`으로 다운로드
- `Referer` 헤더 주입(CDN 핫링크 보호 대응)
- 내려받은 파일은 공유 캐시 `~/Library/Application Support/GadgetCut/media`에 URL 해시 파일명으로 저장하고, 프로젝트를 저장할 때 `media/`로 복사한다.

## 4. 상품 페이지 추출 (앱 내 WKWebView)
- 앱 안의 `WKWebView`가 상품 URL을 열고 렌더된 DOM·`<img>` 실제 크기·비디오 소스를 수집한다.
- 추출 순서: JSON-LD `Product` → Open Graph(`og:*`) → 페이지 텍스트.
- 400px 미만 이미지는 제외, 영상은 mp4만 수집한다. 결과는 Pick JSON v2로 만들어 기존 가져오기 검증·다운로드로 이어진다.

## 5. 번역 (LLM)
- 같은 OpenAI 호환 `chat/completions`를 쓴다. 입력은 번호를 붙인 줄 목록으로 보내고, 응답은 `{"translations": [...]}` JSON 객체를 기대한다. 응답 개수가 입력 개수와 다르면 실패로 처리한다.
- 실패 시 가짜 번역을 만들지 않고 오류만 보여 준다.

## 6. 무료 음원 카탈로그 (Openverse)
- `GET https://api.openverse.org/v1/audio/?q=…&license=cc0,pdm&page_size=20` (키 불필요)
- 결과마다 제목·제작자·라이선스·길이·직접 오디오 URL·원본 링크가 온다.
- 앱은 음악을 번들에 담지 않는다. 선택한 트랙만 `~/Library/Application Support/GadgetCut/music`에 내려받아 BGM으로 쓴다.

## 금지
- 마켓 공식 API·다중 페이지 크롤링·어필리에이트 링크 교체는 v0.1 범위 밖. (사용자가 입력한 상품 링크 1개를 앱 안 WKWebView로 여는 §4 추출은 예외.)
- 텔레메트리·분석 전송 없음.
