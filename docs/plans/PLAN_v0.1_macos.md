# PLAN v0.1 — GadgetCut (macOS)
> 생성일: 2026-11-13 | 플랫폼: macos | 상태: 착수
> design_profile: `custom` (다크 프로) | 지원 언어: en(기본) + ko
> 이전 문서: `docs/PRD.md` · `docs/DESIGN.md` · `docs/TODO.md`

## 1. 목표 (1줄)
상품 JSON 하나로, 내 목소리와 내 자막 스타일이 적용된 60초 가젯 영상을 16:9/9:16으로 완성하는 macOS 앱.

## 2. 배경과 전략
### 2.1 이전 시도의 교훈
- 초기 기획은 웹+맥 모노레포, 마켓 API, 어필리에이트 교체, 발행 파이프라인까지 한 앱에 넣어 **영상이 부기능**이 됐다.
- 최근 출력물은 9.5초·720p·24fps 테스트 클립이었고, 첫 프레임은 정적인 타이틀 카드였다.
- 사용자가 꼽은 불만 5개: ① 슬라이드쇼 같은 영상 ② 앱의 복잡도 ③ 자막·템플릿 디자인 ④ 수집·링크 안정성 ⑤ 대본·목소리 품질.

### 2.2 경쟁 앱에서 가져온 문법
| 앱 | 가져올 것 |
|---|---|
| Vrew | 포맷 먼저 → 생성 1버튼, **대본이 곧 타임라인** |
| YouTube Create | Export 게이트(비율·길이·음량 자동) |
| Kapwing | 자막 프리셋 + Safe Zone 미리보기 |
| HeyGen | 생성 전 계획/미리보기 승인 |

### 2.3 전략
범용 편집기를 만들지 않는다. **“상품 JSON → 가젯 영상 컴파일러”**로 좁힌다.
핵심은 ① 장면 카드(1문장=1장면) ② 채널 스타일 프리셋 ③ 로컬 목소리 복제 ④ 미리보기=Export 동일 렌더러.

## 3. 범위
### 포함 (v0.1)
- 단일 상품 제작 + JSON 2~10개 Top N 라운드업
- Pick JSON v2 가져오기, 이미지·영상 다운로드/캐시
- 앱 내 WKWebView 상품 링크 추출
- 대본 생성·수정, 장면 카드 편집, 장면 단위 재작성
- 로컬 TTS(Qwen3-TTS 1.7B 기본 + VoxCPM2-8bit 선택, 둘 다 내 목소리 레퍼런스 사용), 문장별 합성/캐시, 발화 속도 0.80~1.20×
- 대본 번역·더빙(원문 보관·복원)
- 자막 스타일·위치 편집(프리뷰 드래그, 비율별 저장), 세이프 존 가이드
- 인트로/아웃트로, BGM·자동 덕킹, Openverse CC0/PD 음원 카탈로그
- 16:9/9:16, 1080p30 Export + SRT·YouTube 설명문·썸네일
- 프로젝트 라이브러리·프로젝트별 문서 창·전역 내보내기 큐
- 프로젝트 저장/열기, en/ko, DebugPanel

### 제외 (v0.2 이후)
- 마켓 공식 API·다중 페이지 크롤링·어필리에이트 링크 자동 교체 (P3)
- 자동 YouTube 업로드
- 멀티트랙·키프레임·색보정·마스크
- 웹/서버/계정/협업
- 앱 스토어 배포 (HARD)

## 4. 사용자 시나리오 (v0.1)
1. Pick JSON을 붙여넣거나 파일을 연다.
2. 상품 카드에서 이미지 8장·영상 1개·스펙을 확인하고 불필요한 미디어를 뺀다.
3. 스타일 프리셋(가격충격형)과 목소리를 고르고 **대본 만들기**.
4. 6~8개 장면 카드가 생성된다. 문장을 고치고 어색한 장면만 재생성한다.
5. 프리뷰에서 자막을 드래그하고 폰트·색·외곽선을 바꾼다.
6. 인트로/아웃트로와 BGM을 넣고 9:16 프리셋을 확인한다.
7. Export → `~/Movies/GadgetCut/{slug}-{yyyymmdd-HHmm}-{169|916}.mp4` + 같은 base의 SRT·`-youtube.txt`·`-thumb-{169|916}.png`.

## 5. 화면/정보 구조
```
┌ Step Bar ─ 수집 · 구성 · 다듬기 ───────────── [16:9 ▾] [Export] ┐
│ 좌 280pt          │ 중앙 프리뷰               │ 우 320pt        │
│ 상품/미디어       │ 실제 캔버스               │ 인스펙터        │
│ 또는 장면 목록    │ 자막 드래그 · Safe Zone   │ 자막/미디어/장면 │
├───────────────────┴───────────────────────────┴─────────────────┤
│ 대본 │ 자막 스타일 │ 음성 │ BGM │ 인트로·아웃트로                │
└─────────────────────────────────────────────────────────────────┘
```
- **수집**: 상품 요약, 미디어 그리드, 누락 경고, JSON 원문 보기.
- **구성**: 장면 카드 리스트(종류/문장/미디어/길이), 대본 편집, 장면 재생성. 인스펙터에서 장면별 이미지 크기(60~125%)와 영상 시작점을 조절하고, 트랜스포트의 `선택 장면만 재생`으로 해당 장면만 확인한다.
- **다듬기**: 프리뷰 + 자막 인스펙터 + 음성/BGM/인트로 + Export.
- **설정**: LLM 프로바이더, TTS 모델/목소리, 출력 폴더, 언어, Safe Zone.
- **DebugPanel** (`⌘⇧D`): 단계별 시간, 캐시 적중, 메모리, 에러.

### 5.1 목업 게이트 (`rules/design/mockup.md`)
UI 구현 전에 HTML L2 목업을 만들고 승인받는다. 이전 실패의 “자막·템플릿 디자인 불만”을 구현 전에 걸러 내기 위한 장치다.
- 위치: `docs/mockups/editor/`
  - `index.html` — 화면 목록·플로우·상태
  - `01-import.html` — 수집 (default·empty·error)
  - `02-compose.html` — 구성 (장면 카드·대본·재생성)
  - `03-finish.html` — 다듬기 (프리뷰·자막 드래그·Export 시트)
- macOS 뷰포트 1280×800, en/ko, dark, 실제 샘플 데이터(46달러 충전 스테이션), 오프라인 단일 파일.
- `?state=empty&lang=ko&theme=dark` 파라미터 지원. 콘솔 에러 0.
- `03-finish` 자막 인스펙터에 **외곽선 두께·테두리 여백(0~12px)·비율별 위치**를 노출한다. P0 피드백을 목업 단계에서 눈으로 합의한다.
- 승인 후 `status: approved` + git tag `design-editor-v1`. 이후 수정은 v2.
- 구현은 승인 목업을 기준으로 하고, 벗어난 부분은 세션 로그에 사유를 남긴다.

## 6. 데이터 계약
### 6.1 입력 — Pick JSON v2
```json
{
  "v": 2, "url": "...", "originalUrl": "...", "affiliateUrl": "...",
  "marketplace": "aliexpress", "title": "...", "brand": "",
  "priceText": "USD 46.10", "currency": "USD",
  "images": ["..."], "features": ["..."], "videos": ["..."],
  "description": "...", "hasVideoTag": true, "rating": "", "error": ""
}
```
검증:
- `v == 2`, `title` 비어 있지 않음, `images` 또는 `videos` 1개 이상.
- 누락은 **경고 + 플레이스홀더**로 진행하고 크래시하지 않는다.
- `videos`는 mp4만. m3u8은 제외(기존 계약 유지).

### 6.2 내부 모델 (Swift)
```swift
struct Project: Codable {
    var id: UUID
    var title: String
    var aspect: Aspect              // .landscape16x9 | .portrait9x16
    var stylePresetID: String
    var voiceProfileID: UUID?
    var products: [Product]
    var scenes: [Scene]
    var intro: MediaRef?
    var outro: MediaRef?
    var bgm: BGMRef?
    var createdAt: Date
    var updatedAt: Date
}

struct Product: Identifiable, Codable {
    var id: UUID
    var source: PickPayload         // 원문 보존
    var media: [MediaAsset]
    var selectedImageIDs: [UUID]
}

struct Scene: Identifiable, Codable {
    var id: UUID
    var productID: UUID?
    var kind: SceneKind             // hook | feature | price | cta | intro | outro
    var text: String
    var mediaID: UUID?
    var mediaStart: Double?         // 영상 시작점(초). 없으면 0
    var imageScale: Double?         // 상품 카드 크기 배율. 없으면 1.0
    var originalText: String?       // 번역 전 문장. 번역·더빙에서 채움
    var duration: Double            // TTS 길이로 확정, 수동 가감 가능
    var subtitle: SubtitleOverride?
    var motion: MotionKind          // none | kenBurns | punchIn
}

struct SubtitleOverride: Codable {
    var text: String?
    var normalizedPosition: CGPoint // 0~1, 비율별 저장
    var styleOverride: SubtitleStyle?
}
```

### 6.3 프로젝트 패키지
```
MyProject.gadgetcut/
  project.json      # relative media paths
  autosave.json     # per-package autosave target
  media/            # copied originals (hashed names)
```
- 기본은 **미디어 포함(복사)**. 참조 모드는 경고 + 이동 시 깨짐 표시.
- `project.json`은 사람이 읽을 수 있는 pretty JSON. 버전 필드 `schemaVersion: 1`.
- TTS·썸네일·렌더 캐시는 패키지가 아니라 `~/Library/Application Support/GadgetCut/` 아래에 둔다.

### 6.4 대본 JSON (LLM 출력)
```json
{
  "title": "46달러 충전 스테이션",
  "hook": "이게 46달러라고?",
  "scenes": [
    {"kind": "hook", "text": "...", "visual": "hero", "keyword": "46달러"},
    {"kind": "feature", "text": "...", "visual": "closeup", "keyword": "140W"},
    {"kind": "price", "text": "...", "visual": "price", "keyword": "무료배송"},
    {"kind": "cta", "text": "...", "visual": "cta", "keyword": "링크"}
  ],
  "description": "설명란 초안 + 어필리에이트 고지",
  "titleVariants": ["...", "..."]
}
```
- 장면 수 5~10, 장면당 1~2문장(공백 포함 80자 이내 권장).
- JSON 스키마 검증 실패 시 1회 재시도 → 실패하면 수동 편집 폴백 + `E-MAC-NET-0002`.
- LLM에는 기본적으로 **텍스트만** 전송(이미지 전송 안 함).

## 7. 아키텍처
### 7.1 모듈
```
GadgetCut/
  App/            GadgetCutApp, AppState, AppModel, RootView, AppCommands, ProjectRef, Theme, Localization
  Models/         Project, Product, Scene, MediaAsset, StylePreset, VoiceProfile, TTSEngine
  Services/
    PickImportService      JSON 검증·정규화
    ProductPageExtractor   상품 페이지 파싱(JSON-LD·Open Graph·이미지 크기)
    ProductPageLoader      WKWebView 로딩·DOM 수집
    MediaLibrary           다운로드(Referer)·해시 캐시·프로브·썸네일
    ScriptService          OpenAI 호환·프롬프트·JSON 검증·재시도
    LLMModelCatalog        OpenAI 호환 /models 조회
    TranslationService     장면 대본 번역(LLM)·응답 검증
    StockMusicService      Openverse 무료 음원 검색·다운로드
    RoundupBuilder         Top N 상품 JSON → 한 프로젝트
    ExportCoordinator      전역 내보내기 큐(순차·실패 격리·취소)
    TTSService             사이드카 IPC·엔진 선택·캐시·속도 적용
    PronunciationDictionary 발음 사전 정규화
    BrollPlanner           특징 장면별 영상 배치·시작점 분산
    TimelineBuilder        씬 길이·오디오·자막 큐 계산
    CaptionChunker         단어 단위 자막 분할
    SubtitleRenderer       자막 이미지 렌더·캐시
    FrameComposer          시간 t → 프레임(이미지/영상/자막/오버레이)
    PreviewEngine          CVDisplayLink 30fps, 540p 프록시
    AudioMixer             내레이션+BGM, 덕킹, -14 LUFS
    ExportService          AVAssetWriter H.264/AAC, 진행/취소
    ExportExtras           SRT·YouTube 설명문·썸네일
    ProjectStore           .gadgetcut 패키지 읽기/쓰기
    ProjectLibrary         `~/Documents/GadgetCut` 목록·이름 변경·휴지통
    AutosaveStore          패키지별 자동 저장 JSON
    SettingsStore          UserDefaults + Keychain
  Views/          Library, DocumentWindow, Import, Compose, Finish, PreviewCanvas, ExportWindow, Settings, DebugPanel
  Resources/      tts/tts.py, prompts/*.md, {en,ko}.lproj/Localizable.strings
```

### 7.2 렌더 방식 — 결정적 프레임 렌더러
- **미리보기와 Export가 같은 `FrameComposer`를 호출**한다. (t → CGImage/CVPixelBuffer)
- Export: `AVAssetWriter` + `AVAssetWriterInputPixelBufferAdaptor` (1080p30, H.264 하드웨어 인코더).
- 미리보기: 540p, 30fps. `CVDisplayLink` + Metal/CoreGraphics 뷰. 편집 중에는 15fps로 낮춰도 됨.
- 이미지: 2× 캔버스로 1회 다운스케일 후 캐시. Ken Burns는 `t` 기반 affine 변환.
- 자막: CoreText로 (텍스트·스타일·해상도) 해시 캐시. 프레임마다 다시 그리지 않는다.
- 영상 클립: `AVAssetReader`로 프레임을 읽어 합성. 원본 오디오는 기본 음소거.
- 오디오: 내레이션·BGM을 PCM으로 오프라인 믹스 → AAC 1트랙. `AVAudioMix`에 의존하지 않아 덕킹·라우드니스가 결정적.
- 이 방식은 골든 프레임 테스트가 쉽고, AVComposition의 still-image/애니메이션 제약을 피한다.

> P0에서 프레임 렌더러가 60초 1080p를 120초 안에 못 뽑으면, AVComposition + Core Animation 대안을 측정한다. 기본안은 프레임 렌더러.

### 7.3 파이프라인
```
Pick JSON → 검증 → Product → 미디어 다운로드/프로브
→ ScriptService(LLM) → Script JSON → Scene[]
→ TTS(문장별) → duration 확정 → TimelineBuilder
→ FrameComposer + AudioMixer → PreviewEngine
→ ExportService(1080p) → mp4
```

## 8. 렌더 규격 (v0.1)
- 캔버스: 1920×1080 / 1080×1920, 30fps.
- 코덱: H.264 High, 12–16 Mbps VBR, AAC 192kbps 48kHz, `faststart`.
- 길이: 45~90초 목표(장면 수·TTS 길이로 결정). 최대 3분.
- 장면 전환: 기본 컷, 선택 시 0.25s 크로스디졸브.
- Ken Burns: 1.00→1.08, 0.5s ease-in-out. 상품 영상은 트림 후 원본 오디오 음소거.
- 자막: burn-in. 문장이 길면 구두점/어절 기준 2줄, 최대 폭 80%.
- BGM: 내레이션 구간 -12dB 덕킹(200ms 램프), 페이드 인/아웃 0.5s, 목표 -14 LUFS.
- 인트로/아웃트로: 2.0초/2.5초 고정. 미디어가 없으면 GiftToMe 크림 브랜드 카드, 이미지·영상이 있으면 62% 스크림 위 aspect-fill. 영상은 카드 길이에 맞춰 반복하거나 앞부분을 쓴다. letterbox 선택은 없다.
- 파일명: `{slug}-{yyyymmdd-HHmm}-{169|916}.mp4`. 같은 실행의 SRT·`-youtube.txt`·`-thumb-{169|916}.png`는 영상과 같은 `{slug}-{yyyymmdd-HHmm}` base를 쓴다. 같은 분에 다시 내보내면 `-2` 카운터가 붙는다.

## 9. TTS / LLM
### 9.1 TTS (로컬)
- 엔진: 기본 **Qwen3-TTS 1.7B**, 선택 **VoxCPM2-8bit**. `TTSEngine`이 `config.json`의 `architecture`(`qwen3_tts`/`voxcpm2`)로 모델을 판정하며, 두 엔진 모두 같은 앱 소유 venv에서 실행한다. Qwen은 `ref.txt` 대본이 필수, Vox는 오디오만으로 클론한다.
- 모델: 기본 `~/Library/Application Support/GadgetCut/tts/models`를 스캔하고, 사용자가 지정한 모델 폴더(예: `~/Documents/Files/TTS-MLX-Audio-Models/Qwen3-TTS-12Hz-1.7B-Base-MLX`, `.../VoxCPM2-8bit-MLX`)를 읽기 전용으로 참조한다. Vox 경로가 비어 있으면 앱 모델 폴더 → `~/Documents/Files/TTS-MLX-Audio-Models` → `~/Documents/Files`를 자동 탐색한다. 앱 번들·복사 없음.
- 런타임: 앱 소유 venv `~/Library/Application Support/GadgetCut/tts/venv` (mlx-audio 0.6.5 핀). 다른 앱의 venv·모델은 사용하지 않는다.
- 목소리: `~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav`+`ref.txt`. 설정 > 음성에서 3~20초(권장 5~15초)를 직접 녹음·재생·교체하며 외부에서 복사하지 않는다. 녹음 줄의 `적용된 음성 들어보기`는 현재 엔진·옵션으로 `읽을 대본`을 합성해 바로 재생한다.
- 프로토콜: 1줄 1JSON (`synth`/`status`/`bye`), stdout 진행 로그. `architecture`에 따라 Qwen/VoxCPM2로 분기한다. `language` 표시값은 사이드카에서 `lang_code=korean/english`로 매핑한다. `ref_text`는 대본 **내용**을 보내고, 경로가 오면 사이드카가 파일을 읽어 변환한다(경로 문자열을 대본으로 쓰면 합성이 깨진다).
- 엔진 옵션: Qwen은 언어(app/auto/korean/english)·temperature 0.10~1.20·top-p·top-k·repetition penalty·최대 토큰, Vox는 디퓨전 스텝(8~24)·CFG 2.0~4.0·워밍업 패치·최대 토큰·음성 디자인(instruct)을 설정에서 노출한다. 엔진별 섹션만 표시한다.
- 속도: 두 신경망 엔진 모두 합성 후 `AVAudioUnitTimePitch`로 피치를 유지하며 0.80~1.20×를 적용하고 입력 프레임 비례로 정확히 자른다. `say` 폴백만 기존 rate 방식을 쓴다.
- 캐시 키: `sha256(tts-v4|engine|text|model|refAudioPath|refAudioSize-mtime|refTextPath|refTextSize-mtime|language|speed|dictionary|engineOptions)`. `engineOptions`는 Qwen(temperature·top_p·top_k·repetition_penalty·max_tokens) 또는 Vox(inference_steps·cfg_value·warmup_patches·max_tokens·instruct)다. 재합성은 문장 단위, 파일 prefix는 `qwen-`/`vox-`/`say-`.
- 한국어 정규화: 숫자·단위·가격, 편집 가능한 브랜드 발음 사전(TTS 입력에만 적용, 자막 원문 유지). 기본 `가젯컷`→`가제트 컷`, 사전 기본값 버전으로 기존 저장값을 1회 마이그레이션.
- 폴백: 모델/venv 없으면 macOS `say`(Yuna). UI에 "폴백 음성" 배지 + 로그.
- 품질 가드: Qwen temperature 0.70·top_p 0.90·repetition_penalty 1.5, 길이가 문자 수 대비 비정상이면 0.45로 1회 재시도. Vox는 48kHz 출력, 실측 10스텝 RTF 0.73~0.97·RSS 3.5GB(Qwen 4.8GB).
- P0 측정: RTF, 10문장 발음 샘플, 메모리, 첫 문장 지연.

### 9.2 LLM
- OpenAI 호환: `baseURL`, `model`, `apiKey`(Keychain). 기본 모델 이름은 `glm-5.3-flash`로 두되 **키/URL은 사용자 설정**.
- 모델 선택: `GET {baseURL}/models`(OpenAI `data[].id`, Ollama `models[].name`)를 조회해 설정 메뉴에 표시하고 목록을 캐시한다.
- 프롬프트 프리셋 3종: 가격충격형 / 정보형 / 차분형. 시스템 프롬프트에 금지어·길이·JSON 스키마 명시.
- temperature 0.7, timeout 60s, 재시도 2회(지수 백오프).
- 토큰 사용량을 DebugPanel에 기록. 실패 시 수동 편집 폴백.
- API 키·원문 프롬프트는 로그에 남기지 않는다(마스킹).

## 10. 성능·에러·i18n
- Cold Start ≤1.5s, idle ≤300MB, UI 60fps.
- 미리보기 540p30, Export 1080p30, 렌더 피크 ≤1.5GB, 60초 Export ≤120초.
- 캐시: TTS(문장), 미디어(URL 해시), 썸네일, 자막 래스터.
- 에러 코드: `E-MAC-{CATEGORY}-{NNNN}` — NET/STORE/CACHE/RENDER/ASSET/AUDIO/INPUT/MODEL.
  - `E-MAC-INPUT-0001` Pick JSON 스키마 오류
  - `E-MAC-ASSET-0001` 미디어 다운로드 실패
  - `E-MAC-MODEL-0001` TTS 모델/venv 없음
  - `E-MAC-AUDIO-0001` TTS 합성 실패
  - `E-MAC-NET-0001` LLM 요청 실패
  - `E-MAC-NET-0002` 대본 JSON 검증 실패
  - `E-MAC-RENDER-0001` Export 실패
  - `E-MAC-STORE-0001` 프로젝트 저장/열기 실패
- 사용자 메시지: `error.*` 키(`Localizable.strings`)로 통일. en/ko 키를 1:1로 유지한다.
- i18n: en(기본)+ko `Localizable.strings`. UI 문자열 하드코딩 0.

## 11. 작업 순서
### P0 — 증명 영상 (2~3일)
| ID | 작업 | 완료 기준 |
|---|---|---|
| T-001 | 렌더 랩: 샘플 JSON → FrameComposer → 30초 16:9 mp4 | 재생 가능한 mp4, 자막·Ken Burns 포함 |
| T-002 | TTS 연결: 10문장 합성, RTF/발음/메모리 측정 | RTF ≤0.8(2026-11-14 조정), 샘플 승인 |
| T-003 | 스타일: 자막 3종·Safe Zone·9:16 프리셋 | 16:9/9:16 각 1편 |
| T-004 | 사용자 판정 | **“쓸 만하다” 승인** (게이트) |

#### P0 실측 결과 (2026-11-13, M1 Max)
| 항목 | 결과 | 판정 |
|---|---|---|
| 영상 | 25.57초(5문장) × 2편, 16:9/9:16, 상품 영상 B-roll 3장면 | 통과 |
| 렌더 | 16:9 28.3초(27.1fps) / 9:16 29.8초(25.7fps) | 60초 환산 ~67초, 목표 120초 이내 |
| 메모리 | 피크 185MB / 207MB | 예산 1.5GB 이내 |
| TTS | 오디오 25.56초 / 합성 21.07초, RTF 0.824 | 목표를 ≤0.8로 재조정(2026-11-14), 워밍업 이후 0.59~0.81 |
| 발음 | 숫자·가격·PD 3.1 정상, “가젯”→“과제” | 발음 사전 필요 |
| 음량 | -14.78 LUFS, TP -4.46 dBTP | 목표 -14 ±1 이내 |
| 규격 | 1920×1080 / 1080×1920, 30fps, H.264 + AAC 48k stereo, faststart | 통과 |
| 데이터 | 이미지 8장 중 5장 220×220, images[2] 타상품 | 선택·검증 UI 필요 |
| **사용자 판정** | **2026-11-13 통과** — 목소리·리듬·9:16 자막 적정 | 16:9 자막 여백·위치 조절 요청 |

- 산출물: `~/Movies/GadgetCut/p0-20261113-169.mp4`, `p0-20261113-916.mp4`
- 수정한 렌더러 버그: CVPixelBuffer 상하 반전, 자막 외곽선이 채움을 먹는 문제, 크로스페이드 전역 알파 무시, 자막 줄바꿈/겹침.

### P0.5 — UI 목업 (1일, 승인 게이트)
| ID | 작업 | 완료 기준 |
|---|---|---|
| T-005 | `docs/mockups/editor/index.html` + 3화면 L2 목업 | 1280×800, en/ko, dark, empty/error 상태 |
| T-006 | `open`으로 오프라인 실행·스크린샷 전달 | 콘솔 에러 0, 가로 스크롤 0 |
| T-007 | 사용자 리뷰 1라운드 + `design-editor-v1` 태그 | **승인** (게이트) |

### P1 — v0.1 (2~3주)
| ID | 작업 |
|---|---|
| T-010 | Xcode 스캐폴드, 아이콘, String Catalog, DebugPanel, `build_and_run.sh` |
| T-011 | 모델·프로젝트 패키지·저장/열기 |
| T-012 | Pick JSON 가져오기 + 미디어 다운로드/캐시/프로브 |
| T-013 | ScriptService + 프롬프트 3종 + JSON 검증 |
| T-014 | TTSService + 목소리 프로필 + 캐시 + 폴백 |
| T-015 | TimelineBuilder + 씬 길이/타임코드 |
| T-016 | FrameComposer + PreviewEngine |
| T-017 | 장면 편집(순서/길이/미디어 교체/트림) |
| T-018 | 자막 인스펙터 + 프리뷰 드래그 + 비율별 저장 |
| T-019 | 인트로/아웃트로 + BGM + 덕킹/라우드니스 |
| T-020 | ExportService 16:9/9:16 + 진행/취소/Finder |
| T-021 | 설정 + Keychain + LLM/TTS 연결 테스트 |
| T-022 | i18n en/ko + 에러 메시지 JSON |
| T-023 | 테스트: unit/golden/smoke |
| T-024 | 문서·CHANGELOG·session·DoD |

### P2 — v0.2 (v0.1에 앞당겨 완료)
- 다중 상품 Top N(T-040), 스타일 프리셋 저장/공유(T-037), 단어 단위 자막(T-038), 전역 배치 큐(T-043/T-053), 상품 영상 자동 B-roll(T-039), SRT·YouTube 설명문·썸네일(T-034/T-042)을 v0.1에 포함했다.
- **T-034 SRT·설명란·썸네일 Export** — 영상 옆에 자막·설명란·썸네일을 함께 저장. 완료 기준: 타임코드가 영상과 일치하는 SRT, 제목·가격·링크가 든 TXT, 비율별 PNG 1장.
- **T-035 음성 설정 상태·미리듣기 연결** — 다듬기 음성 탭에 실제 모델/venv/ref 상태와 Qwen·폴백 배지, 목소리 테스트·장면 미리듣기. 구성 화면 음성 버튼도 같은 설정 사용. 완료 기준: 설정 경로에 `config.json`이 없어도 실제 사용 모델을 폴백으로 표시하고, 미리듣기가 Export와 동일한 목소리로 재생.
- **T-036 장면 단위 재작성(FR-2)** — 장면 카드의 `다시 쓰기`가 해당 장면만 LLM으로 재작성하고, 키 없음/실패 시 로컬 대안으로 폴백. 완료 기준: 다른 장면·미디어가 유지되고 80자·키워드 규칙을 지키며 실앱에서 1장면만 바뀐다.
- **T-037 스타일 프리셋 저장/공유** — 두 비율의 자막 스타일·위치를 이름으로 저장하고 칩으로 적용. `.gadgetcut-preset.json` 파일로 내보내기/가져오기. 완료 기준: 재실행 후에도 남고, 같은 이름은 갱신되며, 손상 파일은 안전하게 거부한다.
- **T-038 단어 단위 자막** — 장면 문장을 1~3어절 청크로 나눠 장면 길이에 비례해 표시. 미리보기·Export 동일 경로. 완료 기준: 기존 프로젝트 기본 꺼짐, 단어 모드에서 자막 영역이 시간에 따라 바뀌고 끄면 동일하다.
- **T-039 상품 영상 자동 B-roll** — ready 상품 영상을 특징 장면 최대 3개에 배치하고 시작점을 0/35/65%로 분산. 기존 지정 영상 유지·멱등. 완료 기준: 대본 생성과 `B-roll 자동` 버튼 모두 적용되고, 실앱에서 장면별 시작점이 다르며 재실행 시 변경이 없다.
- **T-042 YouTube 설명문 Export** — 영상 옆 `{runBase}-youtube.txt`에 제목·훅·가격·구매 링크·상품 설명·어필리에이트 고지·Top N 챕터·해시태그를 조립한다. 직접 업로드는 하지 않는다. 완료 기준: 어필리에이트 링크에만 고지가 붙고, 3개 이상 상품은 10초 이상 챕터가 생기며, 단일·2개 상품도 붙여넣기 가능한 설명문이 나온다.
- **T-043 배치 큐(선택)** — 저장된 프로젝트 여러 개를 현재 설정으로 순차 Export. 앱 완료 기준과 무관한 편의 기능으로, 단일 Export 완료 후 착수한다.

### P3 — 완료 후 선택
- **T-059 Direct Way형 정보 배너** — 하단 자막 프리셋 1종 + 상단 순위/제목/가격 배너 + 특징 라벨. 기본은 기존 모양(`minimal`)이고, `direct-way` 프리셋을 고를 때만 켜진다. 출력 그래픽은 `FrameComposer`가 그리고 미리보기·Export가 같은 경로를 쓴다. 지원 언어는 `en`+`ko`이며 리소스는 `Resources/{en,ko}.lproj/Localizable.strings`다.
- 앱 내 URL 추출(T-047), 번역·더빙(T-048), 스톡 음악(T-049)은 v0.1에 포함했다.
- 마켓 공식 API, 다중 페이지 크롤링, 어필리에이트 링크 자동 교체는 계속 범위 밖이다.
- YouTube 직접 업로드와 릴리즈 준비(공증·DMG·배포)는 범위에서 제외한다. Export가 앱의 완료 지점이다.

## 12. 검증 / DoD
### 빌드·테스트
- `./build_and_run.sh debug macos` (없으면 `xcodebuild`).
- smoke ≤10s, unit ≤60s, full ≤5분.
- Golden frames: hook/feature/price/cta × 16:9/9:16, 픽셀 diff 임계값.
- E2E: 샘플 JSON → 60초 Export, 산출물 ffprobe 검증(해상도/fps/길이/오디오).

### M/L DoD
- 플랫폼 명시 / PLAN+TODO / DebugLogger+error_code / 한국어 문서 / smoke+unit / 빌드 성공 / i18n 키 누락 0 / DebugPanel 로그 / error_message en·ko / CHANGELOG / TODO+bd close+session / **스토어 배포 금지 확인**.
- 신규 화면: HTML L2 목업 승인(`design-editor-v1`) 후 구현 / 구현 후 실기 캡처 1장.

## 13. 리스크
| 리스크 | 영향 | 대응 |
|---|---|---|
| 한국어 TTS 품질·속도 | 전체 품질 붕괴 | P0 10문장 측정, 문장 분할, `say` 폴백 |
| 프레임 렌더러 성능 | Export 지연 | P0 측정, 540p 프리뷰, 자막 래스터 캐시, 필요 시 AVComposition 대안 |
| 9:16 재구성 | 상품 잘림·자막 가림 | 비율별 레이아웃 프리셋 + Safe Zone |
| 자막-음성 싱크 | 어긋남 | 문장별 TTS로 정확한 길이, 구두점 기준 분할 |
| 메모리 예산 | 300MB 초과 | 프록시·다운스케일·autoreleasepool, 1.5GB override 기록 |
| 알리 CDN 핫링크 | 다운로드 실패 | Referer + 캐시, 실패 시 플레이스홀더 + 로그 |
| BGM 라이선스 | 영상 정지 | 번들 음악 없음. 사용자 파일 또는 Openverse CC0/PD만 사용하고 출처 기록 |
| 대본 모델 장애 | 생성 실패 | 재시도·수동 편집 폴백·명시적 에러 |
| 프로젝트 이동 | 경로 깨짐 | 기본 미디어 포함, 참조 모드 경고 |

## 14. 일정·예산
- P0 2~3일 → 사용자 판정 → P1 2~3주 → P2 1~2주 → P3 1주+.
- 예상의 2배를 넘으면 즉시 중단하고 현재 상태·남은 일을 보고한다 (`workflow.md` §8).
- 외부 비용: LLM 토큰만. TTS·렌더는 로컬 0원.

## 15. 결정 기록
| 날짜 | 결정 | 근거 |
|---|---|---|
| 2026-11-13 | design_profile `custom` 다크 프로 | 영상 도구의 프리뷰 중심 UI, 아이콘 액센트 |
| 2026-11-13 | v0.1은 단일 상품 완성도 우선 | 품질 기준을 먼저 세우고 v0.2에서 다중 |
| 2026-11-13 | 기존 Qwen3-TTS 1.7B + ref 재사용 | 모델 3.6GB·venv·목소리 샘플 이미 존재 |
| 2026-11-13 | 불만 5개 전부 해결 대상 | 슬라이드쇼·복잡도·자막·수집·대본/목소리 |
| 2026-11-13 | macOS 26+, bundle `com.borasarang.GadgetCut` | 규칙·아이콘·배포 전략 |
| 2026-11-13 | 미리보기=Export 동일 프레임 렌더러 | WYSIWYG·골든 테스트 |
| 2026-11-13 | UI 구현 전 HTML L2 목업 승인 | `rules/design/mockup.md`, 디자인 불만 선제 차단 |
| 2026-11-13 | P0 통과. 16:9 자막 기본 y=0.84, 테두리 여백 조절 추가 | 사용자 피드백: 테두리-글씨 여백·상단 치우침, 앱에서 조절 |
| 2026-11-13 | 9:16 승인 위치(y 0.76)는 유지 | 사용자 “자막 적당함, 답답하지 않음” |
| 2026-11-14 | YouTube 직접 업로드 제외, Export가 앱 완료 지점 | 사용자가 업로드 기능을 진행하지 않기로 결정 |
| 2026-11-14 | 릴리즈 준비를 TODO에서 제외 | 사용자가 원할 때 별도로 릴리즈하기로 결정 |
| 2026-11-14 | 설명문을 YouTube 설명문으로 확장 | 붙여넣기만으로 업로드 준비가 끝나도록 하기 위해 |
| 2026-11-18 | Direct Way형 정보 배너를 opt-in 프리셋으로 추가 | 기존 프로젝트의 픽셀을 바꾸지 않으면서 참고 채널의 구성을 재현하기 위해 |
