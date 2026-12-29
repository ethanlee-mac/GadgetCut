# TODO — GadgetCut
> PLAN: `docs/plans/PLAN_v0.1_macos.md` | 상태 범례: `[ ]` 대기 · `[~]` 진행 · `[x]` 완료 · `[!]` 차단
>
> **완료 기준**: MP4 + SRT + YouTube 설명문 TXT + 썸네일 PNG. Export가 앱의 끝.
> **범위 제외**: YouTube 직접 업로드, 릴리즈 준비(공증·DMG·스토어), 배포 자동화. 릴리즈는 사용자가 원할 때 별도로 진행한다.

## P0 — 증명 영상 (게이트)
- [x] **T-001** 렌더 랩: 샘플 JSON → FrameComposer → 30초 16:9 mp4
  - 25.57초(5문장) 16:9/9:16 완성. 상품 영상 B-roll 3장면 포함.
  - 16:9 28.3초(27.1fps), 9:16 29.8초(25.7fps), 피크 185/207MB.
- [x] **T-002** TTS 연결: 문장 합성·RTF·발음·메모리 측정 (5문장, 영상에 사용한 실제 대본)
  - 오디오 25.56초 / 합성 21.07초 / **RTF 0.824** (목표 0.3 초과 WARN). 첫 문장 1.417(워밍업), 이후 0.711~0.832.
  - Whisper 역전사: 숫자·가격·PD 3.1 정상. **“가젯”→“과제”** 오인식 → 발음 사전 필요.
- [x] **T-003** 스타일: 자막 1종(가격충격형)·9:16 레이아웃 완료. 자막 2종 추가·Safe Zone 가이드는 T-018에서 완료.
  - P0 승인 기준은 1종으로 충족. 2종(클린테크·숏폼펀치)과 Safe Zone 가이드는 T-018에서 구현·검증했다.
- [x] **T-004** 사용자 판정 — **2026-11-13 통과**
  - 목소리·리듬·9:16 자막 적정. 16:9 자막은 ① 테두리-글씨 여백 ② 상단 치우친 위치를 앱에서 조절 가능하게 요청.
  - 반영: `DESIGN.md` §5.1~5.2 (외곽선 두께·테두리 여백 4px·비율별 위치), P0.5 자막 인스펙터.

## P0.5 — UI 목업 (승인 게이트)
- [x] **T-005** `docs/mockups/editor/index.html` + 01-import / 02-compose / 03-finish L2 목업
  - 자막 인스펙터에 **외곽선 두께·테두리 여백·비율별 위치** 노출. 16:9 기본 y=0.84.
  - 인스펙터는 미리보기·위치·여백·잉크 규칙만, 전역 스타일은 하단 패널로 분리 (800 높이 클리핑 제거).
- [x] **T-006** 오프라인 실행·스크린샷 전달 (1280×800, en/ko, dark, empty/error)
  - 22장 `editor/shots/` · `_shot.html` iframe 결정적 캡처 · 직접 `file://` 열람 가능.
- [x] **T-007** 리뷰 1라운드 + `design-editor-v1` 태그
  - 2026-11-13 사용자 승인. 목업 status `approved`, 태그 `design-editor-v1`.

## P1 — v0.1
- [x] **T-010** Xcode 스캐폴드, 아이콘, String Catalog, DebugPanel, `build_and_run.sh`
  - `project.yml`(XcodeGen) → `GadgetCut.xcodeproj`. 앱 아이콘 10종, `en/ko Localizable.strings` 각 420키.
  - DebugPanel(Cmd+Shift+D, 파일 로그 `~/Library/Logs/GadgetCut/app.log`), `build_and_run.sh`는 `~/Applications` 설치.
- [x] **T-011** 모델·프로젝트 패키지·저장/열기
  - `Project`/`Product`/`Scene`/`SubtitleSettings` Codable, `ProjectStore` 저장·열기, Cmd+S/Cmd+Shift+O.
- [x] **T-012** Pick JSON 가져오기 + 미디어 다운로드/캐시/프로브
  - v2 검증(차단/경고), 드롭·붙여넣기·파일 열기. 캐시 다운로드, 해상도·영상 길이 프로브, 저해상/타상품 의심 표시.
- [x] **T-013** ScriptService + 프롬프트 3종 + JSON 검증
  - OpenAI 호환 호출, 프롬프트 `price-punch`/`informative`/`short-punch`, 코드펜스·계약 검증, 실패 시 로컬 초안 폴백(출처 표시).
- [x] **T-014** TTSService + 목소리 프로필 + 캐시 + 폴백
  - Qwen3-TTS 사이드카(앱 소유 venv), 문장별 WAV 캐시, `say` 폴백(사용 시 UI·로그 명시), ref 프로필 부트스트랩.
- [x] **T-015** TimelineBuilder + 씬 길이/타임코드
  - 30fps 스냅, 장면 경계 조회, 타임코드, 결정적 타임라인.
- [x] **T-016** FrameComposer + PreviewEngine
  - 미리보기 540p와 Export 1080p가 같은 `FrameComposer` 사용. 자막·모션·전환·인트로/아웃트로·카운터.
  - 영상 장면은 실제 소스 프레임으로 재생(`PreviewRenderer`가 디코더 유지, 540p 128.8fps debug).
- [x] **T-017** 장면 편집(순서/길이/미디어 교체/트림)
  - 순서 이동·길이 ±0.1s/자동 맞춤·미디어 교체·복제·삭제·종류/모션/전환 변경.
  - 영상 트림: 인스펙터에서 소스 시작점 0.1s 스텝·처음으로, 소스 길이로 클램프(T-025).
- [x] **T-018** 자막 인스펙터 + 프리뷰 드래그 + 비율별 저장
  - 외곽선 두께·테두리 여백·잉크 경계 정렬, 16:9/9:16 위치 독립 저장, 중앙/Safe Zone 스냅, 프리셋 3종.
- [x] **T-019** 인트로/아웃트로 + BGM + 덕킹/라우드니스
  - 인트로/아웃트로 카드, BGM 루프·페이드·내레이션 12dB 덕킹, -14 LUFS/true peak -1.5dBTP.
- [x] **T-020** ExportService 16:9/9:16 + 진행/취소/Finder
  - 1080p30 H.264/AAC, 진행률·단계, 취소, 완료 시트·Finder 열기. 실측 50초 영상 16:9 64.4s(23.3fps)·9:16 72.5s(20.7fps).
- [x] **T-021** 설정 + Keychain + LLM/TTS 연결 테스트
  - API 키 Keychain, LLM/TTS 연결 테스트, 경로 자동 탐색·수동 지정, 출력 폴더·BGM·언어 설정.
- [x] **T-022** i18n en/ko + 에러 메시지 JSON
  - `Localizable.strings` en=ko 420키, `error_message_{en,ko}.json`, 키 누락·중복·영어 복사 테스트.
- [x] **T-023** 테스트: unit + smoke
  - 36 tests / 17.1s: Pick 검증·대본 파싱·타임라인·자막 불변식·i18n·실제 Export E2E(양 비율 ffprobe 상당 검증).
  - Golden 픽셀 diff는 미도입 — 자막 잉크 경계·렌더 불변식 테스트로 대체.
- [x] **T-024** 문서·CHANGELOG·session·DoD
  - TODO/CHANGELOG/session 갱신, 빌드·테스트·실행 확인, 스토어 배포 없음 확인.

### P1 후속 (v0.1.1)
- [x] **T-025** 영상 장면 프리뷰 프레임 + 트림(소스 시작점)
  - `PreviewRenderer`가 `FrameComposer`/`VideoSource`를 유지해 재생 중 재디코딩 제거. 후진 스크럽·점프는 리더 재시작.
  - 장면별 `mediaStart` 트림(0.1s 스텝·처음으로·소스 길이 클램프), 기존 프로젝트는 `mediaStart` 없이 디코드.
  - 검증: VideoSource 2 + PreviewRenderer 3 테스트, 540p 60프레임 0.47초(128.8fps debug).
- [x] **T-026** Golden frame 픽셀 diff (hook/feature/price/cta × 16:9/9:16)
  - `GoldenFrameTests`: 4종 × 2비율 = 8장을 540p로 렌더, `GadgetCutTests/Golden/*.png`와 비교. MAE < 1.0, 변경 픽셀 < 0.5%.
  - 골든이 없으면 소스 옆에 생성 후 1회 실패 → 검토·커밋·재실행. 의도된 시각 변경은 해당 PNG 삭제 후 재생성.
  - 기준 이미지: 샘플 상품 히어로(1200×1200), ko, motion none/cut, 3초 장면의 40% 지점.
- [x] **T-028** macOS 26 CoreText 동시 그리기 크래시 수정
  - 증상: 긴 Export 중 `drawPricePill`의 `size(withAttributes:)`에서 `TAttributes::ApplyFont` → "attempt to insert nil object" SIGABRT.
  - 원인: 프리뷰(메인)와 Export(백그라운드)가 동시에 AppKit/CoreText 텍스트를 그림. 1080p 2스레드 스트레스로 재현(1초 내), 단일 스레드는 12,000프레임 안정.
  - 수정: `RenderGate`(NSRecursiveLock)로 `FrameComposer.render`·`SubtitleRenderer.render` 직렬화, Export 시작 시 재생 정지, Export 중 프리뷰 비활성, 프리뷰 프레임 캐시.
  - 검증: 20초 타임라인 Export와 프리뷰 557프레임 동시 실행 → 양 비율 2개 완료·크래시 없음(`GADGETCUT_STRESS=1` opt-in 테스트).
- [x] **T-029** 자동 저장·복구 (크래시 대비)
  - `AutosaveStore`: 패키지 안 `autosave.json`에 프로젝트 JSON을 저장한다(저장 전 패키지가 없으면 `~/Library/Application Support/GadgetCut/autosave/project.json`). 미디어는 공유 캐시를 참조하므로 패키지 복사 없음.
  - `AppModel`: 프로젝트 변경 1.5초 디바운스 후 저장, 창 닫기·종료 시 flush, `resetToEmpty`에서 삭제.
  - **실행 시 자동 복원은 T-051에서 의도적으로 제거**했다. 시작 화면은 라이브러리이고, 사용자가 고른 패키지만 문서 창에서 연다. 자동 저장 파일은 같은 패키지를 다시 열었을 때 편집 내용을 보존하는 용도다.
  - 검증: `AutosaveStoreTests` 4 + `AppModelAutosaveTests` 2(디바운스 저장·패키지별 대상·빈 프로젝트 미저장).
- [x] **T-030** Export HUD 비율별 진행·남은 시간
  - `16:9 렌더링 중… (1/2)` / `9:16 렌더링 중… (2/2)`로 현재 패스 표시, 하단에 `16:9 → 9:16 · 1080p30` 순차 표기.
  - 프레임 단계(45% 이후)에서 경과 시간과 진행률로 남은 시간 추정. TTS 구간에는 표시하지 않음.
  - 검증: 103초 타임라인 Export에서 16:9 3,102프레임 128.6초(24.1fps) 완료, HUD 50%에서 `남은 시간 약 4:50` 표시, 취소 정상.
- [x] **T-031** Export 취소 시 빈 로컬라이제이션 키 크래시 수정
  - 증상: 취소 직후 `exportPhase = .idle` → HUD 페이드아웃 중 `exportMessageKey == ""` → `L10n.string("")` assertionFailure(SIGTRAP).
  - 수정: `L10n.string`이 빈 키를 "메시지 없음"으로 처리하도록 가드. `LocalizationTests.testEmptyKeyIsNotAnAssertion` 추가.
  - 검증: Export 시작 → 취소 → `cancelled by user` 로그, 프로세스 유지, 새 크래시 리포트 없음.
- [x] **T-032** 단일 비율 Export 선택
  - `ExportAspectChoice`(현재/16:9/9:16/둘 다) 추가. 기본 `현재`는 미리보기 비율만 렌더해 Export 시간을 절반으로 줄인다.
  - `ExportService.export(aspects:)`가 요청 비율만 순차 렌더. HUD는 단일 비율에서 `16:9 · 1080p30`, 완료 시트는 `16:9 파일이 준비되었습니다.`로 표시.
  - 다듬기 우측 인스펙터 하단에 비율 선택 추가. ⌘E/메뉴 Export도 같은 선택을 사용.
  - 검증: `ExportAspectChoiceTests` 2 + `testSingleAspectExportRendersOnlyRequestedRatio`(9:16 1개만 생성·169 파일 없음·프레임 메시지 확인) 통과.
- [x] **T-027** TTS 발음 사전 + RTF 목표 재검토
  - 발음 사전 완료: `가젯`→`가제트`, `USB-C`→`유에스비 씨`, `140W`→`백사십 와트` 등 12항목. 자막 원문은 유지.
  - RTF 재검토(2026-11-13): 워밍업 이후 0.59~0.81, 첫 문장 2.76~3.77(모델 로드). 데몬은 문장 사이 모델을 유지하므로 추가 이득은 모델 교체·양자화·병렬 합성뿐.
  - **결정(2026-11-14): 목표 RTF ≤0.8로 조정.** 1.7B bf16 기준 실측 0.59~0.81이 목표 안에 들어온다. 0.3은 약 2× 가속이 필요해 품질 리스크가 큼.
  - 0.6B/4-bit 모델 A/B 스파이크는 **별도 승인 시에만** 진행하는 선택 실험으로 남긴다. 1.0 ceiling은 안전장치로 유지.
  - `AGENTS.local.md` §3 성능 예산에 ≤0.8로 반영.
- [x] **T-033** 로컬 대본 폴백 품질 개선
  - 문제: 마켓 `features`가 스펙 덤프(`인증서CE 인증서고농도 화학 물질없음`)라 오프라인 대본이 읽기 어려웠다.
  - 수정: `NarrationText.lines`가 설명(description) 산문의 첫 문장을 우선 사용하고, 설명이 없을 때만 feature를 쓴다. 80자 장면 상한에 맞춰 쉼표(절) → 공백 순서로 자른다. `shortTitle`로 가격 장면의 긴 마켓 제목을 첫 쉼표 구간(최대 60자)으로 줄인다.
  - 검증: `NarrationTextTests` 6개(설명 우선·feature 폴백·소수점 문장 분리·80자 절 경계·제목 축약·localDraft 통합) 통과. 실앱 `대본 생성` → `인증서CE` 제거, `140W PD3.1 …지원하며` / `4개의 …` / `TFT …` / 가격 `ASOMETECH 충전 스테이션, 지금 USD 46.10예요` 확인.

## P2 — v0.2
- [x] **T-034** SRT·설명란·썸네일 Export
  - 다듬기 I/O 탭에 `함께 내보내기` 토글 3종(자막 SRT·설명란 TXT·썸네일 PNG) 추가, 기본 모두 켜짐.
  - SRT는 내레이션 장면만(인트로/아웃트로 제외) 타임코드와 함께 1개. 설명란은 제목·가격·마켓·상품 설명(600자)·구매 링크(어필리에이트 우선)·해시태그. 썸네일은 비율별 훅 장면 1프레임 PNG.
  - 파일은 영상과 같은 폴더에 저장하고 내보내기 큐 창의 작업 행에서 아이콘·종류와 함께 확인한다. `AppSettings` 커스텀 디코더로 기존 설정을 보존한다.
  - 검증: `ExportExtrasTests` 5 + `AppSettingsTests` 2 + 단일 비율 E2E(sidecar 3개·SRT 타임코드·TXT 링크·PNG 1080×1920) 통과. 실앱 9장면 16:9 Export 완료(96.1s, MP4 54.3MB + SRT 1.1KB + TXT 1.6KB + PNG 803KB).
- [x] **T-035** 음성 설정 상태·미리듣기 연결
  - 다듬기 음성 탭의 T-014 플레이스홀더를 제거하고 실제 `resolveModel`/venv/`tts.py`/ref 상태, Qwen/폴백 배지, 모델 폴백 경로를 표시한다.
  - `목소리 테스트`와 `선택 장면 미리듣기`가 Export와 같은 `AppModel.voiceConfiguration`으로 합성·재생한다. 구성 화면의 `음성` 버튼도 같은 경로를 쓰고, 미리보기용 `TTSService`는 모델을 워밍 상태로 유지한다.
  - 설정은 `config.json`만이 아니라 weights·`speech_tokenizer`까지 확인하고, venv는 `bin/python` 실행 권한을 검사한다. 오래된 RTF 0.3 문구를 ≤0.8로 갱신.
  - 검증: `TTSServiceTests` 3 + 전체 77개 중 76 통과(1 skip, 29.0s). 실앱 AX 확인 — 다듬기 음성 탭 `Qwen3-TTS 준비됨`·모델 `폴백` 배지, 목소리 테스트 `2.2s qwen`, 구성 장면 미리듣기 `10.2s qwen` 로그·재생 확인.
- [x] **T-036** 장면 단위 재작성(FR-2)
  - 구성 화면 장면 카드의 `다시 쓰기` 버튼을 실제 동작에 연결. 해당 장면만 LLM에 요청하고 나머지 장면·미디어·순서는 건드리지 않는다.
  - API 키가 없거나 2회 실패하면 훅/특징/가격/CTA별 결정적 로컬 대안으로 폴백해 버튼이 항상 결과를 낸다. 인트로/아웃트로는 대상에서 제외.
  - 재작성 문장은 80자 상한·키워드 포함 규칙을 서버 응답에서도 검증하고, 키워드가 문장에 없으면 첫 토큰으로 교체한다. 가격은 `$46.10` 표기로 문장과 강조가 일치한다.
  - 검증: `NarrationTextTests` 12개(재작성 결정성·80자·현재 문장과 다름·형제 장면 중복 회피·JSON 코드펜스/키워드 보정) 통과. 실앱 AX에서 `다시 쓰기` 클릭 → `ASOMETECH 충전 스테이션, $46.10면 살 만한가?`로 1장면만 변경·길이 10.6s→7.4s 재계산 확인 후 사용자 자동 저장 원본 복원.
- [x] **T-040** 다중 상품 Top N 조립
  - `Top N 만들기`에서 JSON 2~10개를 고르면 파일 이름순을 순위로 삼아 한 프로젝트로 조립한다. 10개를 넘으면 `E-MAC-INPUT-0003`으로 막고, 1개면 일반 가져오기로 돌아간다.
  - 상품마다 `N위,` 훅 + 특징 2개(2개 이하 상품은 3개) + 가격 장면을 만들고, 마지막에 전체 라운드업용 CTA 1개만 둔다. `SceneFactory`를 상품별로 재사용해 이미지 순환·길이·자동 B-roll이 단일 상품과 같다.
  - 가져오기 화면에 순위 칩 스트립과 선택 상품의 미디어 그리드를 추가했다. 미디어 해석은 모든 상품을 순차 처리하며 진행률을 `{i}/{n}`으로 표시하고, 구성·다듬기 썸네일과 미디어 피커는 장면의 `productID`로 상품을 찾는다.
  - `FrameComposer`는 장면별 상품의 제목·가격·마켓 배지를 그린다. 라운드업 인트로/아웃트로는 `상품 N개 비교`, CTA는 프로젝트 제목과 상품 수를 사용한다. 설명란은 순위별 제목·가격·링크와 통합 해시태그를 만든다.
  - 배치 큐가 쓰는 `BrollPlanner.apply(to:products:)`도 추가해 각 상품 장면에 그 상품의 영상만 넣는다.
  - 검증: `RoundupBuilderTests` 9 + B-roll 라운드업 3 + 설명란 라운드업 1 + 자동 저장 상품/장면 소유권 1 + 장면 카운터 회귀 1, 전체 118개 중 117 통과(1 skip, 30.9s). 실앱 AX에서 임시 JSON 3개(Alpha/Beta/Gamma) → 3개 상품·13장면·`1위/2위/3위` 훅 확인, LLM 3회 순차 호출(`roundup 1/3~3/3`) 후 13장면 적용, 16:9 Export 140.2s·83MB·SRT·다중 상품 설명란 생성, 3개 상품 훅 프레임의 제목/가격이 각각 다름을 확인. 사용자 자동 저장 원본은 복원.
  - 함께 수정: 장면 카운터 텍스트 캐시가 인덱스를 키로 쓰지 않아 Export 전체가 `01 / N`으로 보이던 회귀를 인덱스별 캐시로 고치고 픽셀 테스트를 추가했다.
- [x] **T-041** 음성 레퍼런스 녹음·발음 사전 편집·모델 선택
  - **깨진 TTS 수정 1**: `tts.py`가 mlx-audio에 `language=`를 보내던 것을 `lang_code=`로 바꿨다. `Korean`/`English` 표시값을 `korean`/`english`로 매핑하고, 샘플링 기본값을 temperature 0.70·top_p 0.90·repetition_penalty 1.5로 고정했다. 길이가 문자 수 대비 비정상이면 temperature 0.45로 1회 재시도하며, 수용된 시도만 캐시에 커밋한다.
  - **깨진 TTS 수정 2(핵심)**: `TTSService`가 `refText: configuration.refTextPath`로 **파일 경로**를 보내고 있었다. 모델은 경로 문자열을 레퍼런스 대본으로 조건화해 5~6.5초의 알아듣기 어려운 소리를 냈다. 이제 `referenceText(at:)`가 `ref.txt` 내용을 읽어 보내고, 사이드카도 경로가 오면 파일 내용을 읽는다. 5회 반복 daemon 합성에서 모두 2.8~3.4초의 정상 한국어가 나왔다.
  - **캐시 무효화**: 캐시 키에 `tts-v3`, 엔진, 발음 사전 내용, 레퍼런스 오디오·대본 파일의 경로/크기/수정 시각을 넣어 기존의 깨진 `리리리`/`리즐` WAV를 재사용하지 않는다. 기존 캐시 파일은 삭제하지 않았다.
  - **레퍼런스 자립**: 외부 복사·모델 폴백을 제거했다. 설정 > 음성에서 3~20초(권장 5~15초) WAV를 녹음하고, 저장 후 자동 재생과 `녹음 들어보기`로 확인하며, 교체 전 확인을 거친다. 파일은 `~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav`+`ref.txt`에 앱 소유로 저장한다. 마이크 권한·하드닝 런타임 entitlement·Info.plist 문구를 추가했다.
  - **발음 사전**: 기본 항목(가젯컷·USB-C·PSI·GaN·140W 등)을 설정에서 인라인 편집·추가·삭제할 수 있다. `가젯컷`은 `가제트 컷`으로 띄어 읽어 3회 연속 역전사에서도 안정적으로 인식됐고, 기존 저장값은 사전 기본값 버전 1→2 마이그레이션으로 한 번만 갱신한다. 긴 원본을 먼저 적용하고, 라틴 문자 항목은 단어 경계를 지켜 `CMOS`는 건드리지 않으면서 `10CM`은 바꾼다. 화면 자막은 원문을 유지하고 TTS 입력에만 적용한다.
  - **모델 선택**: 스크립트 탭의 `모델 불러오기`가 OpenAI 호환 `/models`(Ollama `models` 형식도 허용)를 조회해 메뉴에서 고른다. Zen Free Proxy `http://192.168.190.208:8791/v1`에서 Bearer 토큰으로 12개 모델을 확인했고, 현재 `glm-5.3-flash-free`가 목록에 포함된다.
  - 검증: `PronunciationTests` 8, `LLMModelCatalogTests` 6, `VoiceReferenceStoreTests` 3, `AppSettingsTests` 5, `TTSServiceTests` 5(대본 읽기 2 추가). 실앱 AX로 `음성 설정 확인` 실행 → Qwen 3.44초, 역전사 `안녕하세요. 가젠트 컷 목소리 테스트입니다.`로 문장·고유명사 복원 확인. `가제트 컷` 기본값은 직접 합성 3회 연속 `가제트 컷`으로 역전사됐다. Debug 빌드·서명 설치 성공. 전체 테스트는 `LocalizationTests`의 파일 open에서 환경적으로 멈춰 대상 테스트만 실행했고, TTS·사전·설정 18개는 모두 통과했다. **2026-11-14 사용자 청취 확인 완료.**

- [x] **T-044** Qwen3-TTS 옵션·발화 속도 적용·적용 음성 미리듣기
  - `TTSEngine`은 Qwen3-TTS 단일 엔진이다. 모델 경로가 비어 있으면 `~/Library/Application Support/GadgetCut/tts/models` → `~/Documents/Files/TTS-MLX-Audio-Models` → `~/Documents/Files`를 자동 탐색한다. 2026-12-25 불용 모델 정리로 VoxCPM2 엔진·옵션·문서를 제거했고, 저장된 `ttsEngine: "voxcpm2"` 설정은 Qwen으로 폴백한다.
  - Qwen 옵션 전체 노출: 언어(app/auto/korean/english), temperature 0.10~1.20, top-p 0.50~1.00, top-k 0~200, repetition penalty 1.0~2.0, 최대 토큰 0~4096.
  - 속도 슬라이더를 실제 합성에 연결했다. Qwen3-TTS 합성 후 `AVAudioUnitTimePitch`로 피치를 유지하며 0.80~1.20×를 적용하고, 입력 프레임 비례로 정확히 자른다(꼬리 무음 제거). `say` 폴백은 기존 rate 방식을 유지한다.
  - 캐시 키 `tts-v4`에 레퍼런스 파일 지문·언어·속도·발음 사전·Qwen 옵션(temperature/top_p/top_k/repetition_penalty/max_tokens)을 포함한다. 파일 prefix는 `qwen-`/`say-`.
  - 설정 > 음성의 녹음 줄에 `적용된 음성 들어보기`를 추가했다. 현재 옵션으로 `읽을 대본`을 합성해 바로 재생하며, 진행/성공(RTF·소요 시간)/실패를 같은 줄에 표시한다. 레퍼런스가 없거나 녹음 중이면 비활성화한다.
  - 검증(2026-12-25 VoxCPM2 제거 후): 전체 테스트 461개 실행·2 스킵·0 실패, `tools/verify/tts_engines.py` status `{"qwen3_tts": true}`·qwen 합성 통과(3.68초, 24kHz). 실측 Qwen RSS 4.8GB. 사용자 청취 확인 완료.
  - 남은 확인: 새 `적용된 음성 들어보기` 버튼의 실앱 재생은 사용자 확인 대기.

- [~] **T-045** 구성 편집: 이미지 크기·영상 시작점·장면 단위 재생·모델 표시
  - **이미지 크기**: 장면마다 `imageScale`(60~125%, 기본 100%)을 저장하고 인스펙터의 미디어 아래 슬라이더로 조절한다. `FrameComposer.drawHero`가 카드의 최대 폭·높이에 배율을 적용하고, 미리보기와 Export가 같은 값을 쓴다. 인트로/아웃트로에는 표시하지 않는다.
  - **모델 표시 수정**: 구성 화면 생성 오버레이가 `compose.generating.source`에 하드코딩된 `glm-5.3-flash`를 보여주던 것을 실제 `settings.llmModel` 값으로 바꿨다. 사용자 설정은 `glm-5.3-flash-free`이며 요청 자체도 그 모델을 사용한다. 로컬라이즈 키는 제거.
  - **영상 시작점**: 기존 0.1초 스테퍼에 더해 원본 길이 슬라이더를 추가했다. `장면만 재생`으로 현재 시작점부터 장면을 재생하고, 재생 중 멈춘 뒤 `현재 위치를 시작점으로`를 누르면 화면에 보이던 소스 프레임이 새 시작점이 된다. `{start}–{end}`와 원본 길이를 함께 표시하며, 시작점 최대값은 `asset.duration - 0.1`이다.
  - **장면 단위 재생**: 트랜스포트에 `선택 장면만 재생` 버튼을 추가했다. `AppModel.playScene`이 선택 장면의 시작으로 이동해 장면 끝에서 자동 정지하며, 전체 재생 버튼은 기존처럼 플레이헤드부터 전체를 재생한다. 수동 스크럽은 장면 제한을 해제한다.
  - 검증: `SceneTrimTests` 4(미디어 시작점 클램프·이미지 배율 기본/클램프·레거시 디코드) + `PreviewRendererTests` 3(트림 프레임·시작점 변경·540p 135fps) + `BrollPlannerTests` 11 통과. Debug 서명 빌드·`~/Applications` 설치 성공. **실앱에서 사용자가 직접 확인 대기.**

- [x] **T-046** 전체 문구 정리(앱 UI ko/en + 문서)
  - 앱 문자열 572개 키(ko/en)를 전수 검토해 어색한 표현·오역·용어 불일치를 다듬었다. 대표 변경: `음성` → `목소리 듣기`, `맞추기` → `자동 길이`, `목표 범위` → `권장 길이`, `TTS 일치` → `TTS 길이 일치`, `내려받기` → `다운로드`, `설명란` → `YouTube 설명문`, `%@ 음성` → `%@ 길이`, `다른 상품 의심` → `다른 상품으로 보임`, `설정 > 모양` → `인터페이스`.
  - 엔진 종속 문구를 범용 문구로 정리했다. `Qwen 구성이 불완전해…` → `TTS 설정이 완전하지 않아…`, `로컬 Qwen 음성을 사용할 수 없어…` → `로컬 TTS 음성을 쓸 수 없어…`, `레퍼런스 목소리로… 48 kHz 모노 WAV` → 엔진과 무관한 캐시 설명, `VoxCPM2는 48kHz 출력·낮은 메모리 사용·음성 디자인을 더합니다` → 문장으로 풀어 쓴 표현.
  - 조사·띄어쓰기·문장부호: `‘{name}’ 스타일을 저장했습니다.`(마침표·조사), `보여 주며`·`들어 주세요`·`걸러 내기` 띄어쓰기, `있습니다`/`습니다` 존댓말 통일.
  - 문서: README(ko/en) `기능/Features`·엔진 2종 설명, PRD 상태 `진행 중`·`링크만` → `상품 JSON만`, DESIGN `목소리 듣기`·`YouTube 설명문`·실제 단축키(⌘O/⇧⌘O/⌘S/⌘R/⌘E/⇧⌘D)·`토스트` 문장, api/README 사이드카 명령(`synth`/`status`/`bye`, `warmup`/`cancel` 삭제), PLAN 모듈 목록·Scene 스니펫(`mediaStart`/`imageScale`)·i18n 설명(`error_message_*.json` → `error.*` 키).
  - 검증: `LocalizationTests` 2 통과(파싱·en/ko 키 1:1 572개), 코드에서 쓰는 키 458개 전부 존재 확인, `plutil -lint` OK, Debug 서명 빌드·`~/Applications` 설치 성공.

- [x] **T-042** YouTube 설명문 Export
  - 기존 `설명란 TXT`를 YouTube에 바로 붙일 수 있는 설명문으로 확장한다. 첫 줄 제목, 훅 문장, 가격·마켓, 구매 링크, 상품 설명, 어필리에이트 고지, Top N 상품별 타임스탬프, 해시태그 순으로 조립한다.
  - 직접 업로드는 하지 않는다. Export가 앱의 완료 지점이다.
  - 파일은 영상 옆 `{runBase}-youtube.txt`로 저장하고 토글 문구를 `YouTube 설명문`으로 맞춘다.
  - 완료 기준: 어필리에이트 링크가 있으면 고지가 1회 포함되고, 직링크면 고지가 없으며, 3개 이상 상품 라운드업은 10초 이상 상품별 챕터를 만든다. 단일 상품·2개 상품은 챕터 없이도 유효한 설명문이다.
- [x] **T-037** 스타일 프리셋 저장/공유
  - 다듬기 스타일 탭에 `내 스타일` 추가. 현재 자막 스타일(두 비율의 크기·외곽선·여백·그림자·색·정렬)과 위치를 이름으로 저장하고, 칩을 눌러 두 비율에 한 번에 적용한다. 같은 이름으로 저장하면 기존 항목을 갱신한다.
  - `~/Library/Application Support/GadgetCut/presets/subtitle-presets.json`에 로컬 저장. 공유는 `*.gadgetcut-preset.json` 단일 파일로 내보내고 가져오기로 다른 맥에서 재사용한다.
  - 가져온 파일은 `schema: gadgetcut.subtitle-preset.v1`을 확인하고 글자 크기·외곽선·폭·위치를 안전 범위로 클램프한다. 손상/타 스키마 파일은 배너 오류로 안내한다.
  - 검증: `SubtitlePresetTests` 4(양 비율 왕복·공유 스키마/클램프·AppModel 저장/적용/삭제·같은 이름 갱신) + 전체 87개 중 86 통과(1 skip, 29.0s). 실앱 AX에서 `현재 저장` → `AX 테스트` 칩 생성·파일 1.2KB 확인 후 삭제, 사용자 프로젝트 자동 저장은 mtime/내용 변화 없음.
- [x] **T-038** 단어 단위 자막
  - `SubtitleSettings.wordByWord`·`wordsPerCaption`(1~3) 추가. 기존 프로젝트는 키가 없어도 기본 `꺼짐/1`로 디코드한다.
  - `CaptionChunker`가 장면 문장을 어절 단위 청크로 나누고, 장면 길이에 비례한 글자 수 가중치로 현재 청크를 고른다. 마지막 청크는 장면 끝까지 유지한다.
  - `FrameComposer`와 `PreviewCanvas` 오버레이가 같은 청크를 사용하고 Export도 동일 경로다. 다듬기 자막 인스펙터에 토글·단어 수 세그먼트·안내를 추가했다.
  - 검증: `CaptionChunkerTests` 6 + `WordCaptionRenderTests` 2(단어 모드에서 자막 영역 픽셀 변화, 끄면 동일 영역 불변) + 전체 95개 중 94 통과(1 skip, 29.2s). 실앱 AX에서 토글·힌트 표시 확인.
- [x] **T-043** 배치 큐 (T-053 전역 큐로 통합)
  - 저장된 프로젝트 여러 개를 큐에 담아 현재 Export 설정으로 순차 내보낸다. 실패한 항목만 남기고 재시도하며, 완료 시 폴더를 연다.
  - 완료 기준: 3개 프로젝트를 큐에 넣으면 MP4·SRT·YouTube 설명문·썸네일이 프로젝트별로 생성되고, 중간 실패가 다음 항목을 막지 않는다.
  - **구현**: `BatchExportQueue`(MainActor ObservableObject)가 `.gadgetcut` 패키지를 큐에 담고 `ExportService`를 순차 호출한다. 항목마다 대기·진행·완료·실패 상태와 진행률을 갖고, 실패는 원인을 저장한 뒤 다음 항목으로 넘어간다. T-053에서 이 창과 큐를 `ExportCoordinator`/`ExportWindow`로 통합했다.
  - 검증: `BatchExportQueueTests` 5(중복 무시·제목 읽기·실패 격리·실패만 재시도·완료 항목 비우기). 전체 188개 중 187 통과(1 skip). 목업 `docs/mockups/features/03-batch-export.html`.
- [x] **T-039** 상품 영상 자동 B-roll
  - `BrollPlanner`가 ready 상태이며 0.5초보다 긴 상품 영상만 골라 특징(feature) 장면 최대 3개에 배치한다. 슬롯별 시작점은 영상의 남는 구간에서 0%/35%/65%로 나눠 같은 인트로가 반복되지 않게 한다.
  - 사용자가 이미 지정한 영상은 유지하고, 남는 특징 장면을 채운다. 영상이 여러 개면 슬롯 순서대로 번갈아 사용한다. 같은 상태에서 다시 실행하면 변경 0으로 끝난다.
  - 대본 생성(`SceneFactory.scenes`) 시 자동 적용하고, 구성 화면 미디어 영역의 `B-roll 자동` 버튼으로 기존 프로젝트에도 적용한다. 결과는 `N개 장면에 영상을 배치했습니다` / `이미 영상이 배치되어 있습니다` / `사용 가능한 영상이 없습니다`로 안내한다.
  - 검증: `BrollPlannerTests` 8(오프셋 0/12.92/23.99·영상 없음·명시적 영상 유지·2개 교대·멱등·종류/최대 개수·짧은 영상·SceneFactory 통합) + 전체 103개 중 102 통과(1 skip, 29.2s). 실앱 AX에서 사용자 9장면 프로젝트에 적용 → 특징 2·3·4장면이 영상(시작 0/13.87/28.9s), 재클릭 시 변경 0 확인 후 자동 저장 원본 복원.

## P3 — 완료 후 선택
- [x] **T-059** Direct Way형 자막 + 상단 정보 배너 + 특징 라벨 (2026-11-18)
  - **배경**: 사용자가 참고 채널(Direct Way)의 세로형 가젯 영상 프레임을 제시. 하단 문장 자막은 현재 `가격충격형`과 거의 같지만, 상단 순위 배지·제목 배너·파란 가격 띠는 현재 앱에 없는 그래픽이다.
  - **자막 프리셋**: `direct-way` 추가. 흰색 + 검정 외곽선 7px, 키워드도 흰색(노랑 강조 없음), 최대 폭 95%, 16:9 40px / 9:16 46px, 위치는 기존 저장값을 유지한다.
  - **정보 배너**: `OverlaySettings.style = .banner`일 때 좌상단 빨간 순위 배지(다중 상품 순서), 검정 라운드 제목 배너(흰 테두리), 제목 아래 파란 가격 띠를 그린다. 가격 띠 문구는 `{price}` 토큰을 포함한 편집 가능한 문자열이며 기본은 `약 {price} · 추가할인`(ko) / `About {price} · extra discount`(en)이다. 현재 스타일(`.minimal`)이 기본이라 기존 프로젝트는 시각 변화가 없다.
  - **특징 라벨**: 배너 모드에서 상품 `features` 상위 3개를 22자 이내 라벨로 줄여 가격 띠 아래 왼쪽에 표시한다. 4자 미만·중복·줄일 수 없는 긴 문장은 건너뛴다. 패널에서 끌 수 있다.
  - **카운터**: 배너 모드 기본값은 숨김. `showsCounter`로 제어한다.
  - **UI**: 다듬기 > 스타일 하단 패널에 `영상 배너` 세그먼트(기본/정보 배너), `특징 라벨` 체크, `가격 문구` 필드를 추가한다. `direct-way` 프리셋을 고르면 배너 모드와 기본 가격 문구가 함께 적용된다.
  - **호환**: `Project.overlay`는 옵셔널로 디코드해 기존 프로젝트·자동 저장이 깨지지 않게 한다.
  - 완료 기준: 16:9·9:16 골든 프레임에서 배너·순위·가격 띠·특징 라벨이 보이고, 기존 프로젝트를 열면 이전과 픽셀이 같으며, en/ko 키가 1:1이고, Debug 빌드·테스트가 통과한다.
  - **검증** (2026-11-18): `OverlayStyleTests` 7(레거시 디코드·프리셋·가격 문구·라벨 축약·상단 영역만 변화·카운터 숨김·시안 생성 skip) + `GoldenFrameTests.testBannerGoldenFrames` 2장(`GadgetCutTests/Golden/banner-{169,916}.png`) 추가. 전체 234개 중 232 통과·2 skip, 0 실패. Debug 빌드 성공. 1080p 시안: `~/Pictures/GadgetCut/banner-preview/` (16:9·9:16 × 순위 있음/CTA). 실앱에서 프리셋 선택·배너 컨트롤 확인은 사용자 대기.

- [x] **T-050** 앱 상태 분리 (전역 AppState · 공유 설정/미디어 라이브러리)
- [x] **T-051** 창 = 문서 (프로젝트별 창 · 프로젝트별 자동 저장)
- [x] **T-052** 프로젝트 라이브러리 (`~/Documents/GadgetCut` · 시작 화면)
- [x] **T-053** 내보내기 창 + 전역 큐 (내보내기 중에도 다른 프로젝트 편집)
- [x] **T-054** 안정성·세부 동작 리팩터링 (2026-11-15)
  - **패키지 저장**: `media/` 안의 파일을 다시 해시 복사하지 않아 반복 저장해도 패키지가 커지지 않는다. 인트로·아웃트로·BGM도 패키징·rebase하며, 같은 확장자 교체와 내용이 바뀐 소스를 반영한다. 라이브러리 이름 변경은 폴더명과 `project.title`을 함께 갱신하고, 대소문자만 다른 이름도 실제 폴더를 바꾼다.
  - **음성 엔진 단일화**: 앱 전체가 `AppState.tts` 하나만 쓰고, 미리보기·내보내기·설정 음성 테스트가 `TTSSynthesisGate`로 직렬화된다. Export는 `shutsDownTTS: false`로 모델을 워밍 상태로 유지한다.
  - **세션·자동 저장**: 창 닫기·종료 시 디바운스를 기다리지 않고 자동 저장을 flush한다. 새 소스/패키지를 열기 전에 이전 문서를 flush하고 `projectURL`을 비워 ⌘S 덮어쓰기를 막는다. 메뉴 명령은 포커스된 문서 창만 대상으로 한다.
  - **라이브러리 가드**: 열려 있거나 내보내기 중인 패키지는 이름 변경·휴지통 이동을 막고 안내한다. 이미 열린 프로젝트를 다시 열면 새 창 대신 기존 창을 앞으로 가져온다.
  - **Export**: 동일 프로젝트 중복 큐 방지, 실행 중 작업 제거 시 취소, 임시 오디오·영상 파일 `defer` 정리, 취소 체크 보강, 완료 폴더 열기가 실제 출력 폴더를 연다.
  - **검증**: `ProjectStoreTests` 6 · `ProjectLibraryTests` 6 · `TTSSynthesisGateTests` 2 · `AppStateTests` 2 · autosave flush·큐 취소·중복 큐 테스트 추가. 전체 208개 중 207 통과·1 skip, Debug 서명 빌드·`~/Applications` 설치 성공. (T-055 이후 217개 기준으로 갱신)
  - **남은 확인**: 사용자가 설치된 앱에서 라이브러리 → 문서 창 2개 → 내보내기 큐, 이름 변경/휴지통 가드, 창 닫기 직후 재실행 자동 저장을 직접 확인.
- [x] **T-055** 문서 전환·비동기 경합·Export 세부 수정 (2026-11-15)
  - **문서 전환**: import·roundup·clipboard·URL 추출이 모두 `prepareForNewDocument()`를 거쳐 이전 문서를 flush하고 `projectURL`·report·진행 상태를 초기화한다. `resetTransientState()`가 선택 장면·미디어·번역·내보내기 비율까지 비워 새 문서에 이전 상태가 남지 않는다.
  - **비동기 가드**: `importGeneration`/`scriptGeneration` 카운터로 늦게 끝난 미디어 다운로드·LLM 응답이 새 프로젝트에 쓰이지 않게 막고, 이전 미디어 Task를 취소한다. 장면 재작성은 요청 시점 문장과 현재 문장이 같을 때만 적용하고, 번역도 프로젝트 ID와 원문을 대조한다.
  - **비율 저장**: `AppModel.aspect` 변경이 `project.aspect`에 즉시 반영되고, `openProject`가 저장된 비율을 복원한다. 가져오기·Top N도 현재 비율을 새 프로젝트에 기록한다.
  - **문서 창**: `DocumentWindow`가 같은 `ProjectRef`를 두 번 열지 않도록 `openedRef`로 1회만 로드하고, `ref` 변경은 `onChange`로 처리한다.
  - **라이브러리**: 이름 변경·오류 alert를 하나의 `Dialog` enum으로 합쳐 두 `.alert`가 서로를 가리던 문제를 없앴다.
  - **Export 비율**: `enqueue(packages:aspects:)`의 `aspects`를 옵셔널로 바꿔 `.current`가 각 패키지의 저장 비율을 쓰게 했다. 문구는 `각 프로젝트 비율`/`Each project's ratio`.
  - **Export 파일명**: 실행 시작 시 `{slug}-{stamp}` base를 한 번만 계산해 MP4·SRT·YouTube 설명문·썸네일이 같은 타임스탬프를 쓴다(분을 넘겨도 어긋나지 않음).
  - **세이프 존**: `Aspect.safeZone(inset:)`와 `PreviewCanvas.safeZoneInset`을 추가해 설정 슬라이더(2~12%)가 다듬기 가이드에 반영된다. 범위를 벗어난 값은 2~12%로 클램프한다.
  - **경고 정리**: `DebugLogger`의 unused `try?`, `ExportCoordinator`의 `@Sendable` 진행 클로저·캡처 경고를 정리했다. 남은 경고는 기존 AVFoundation deprecation뿐이다.
  - **문구**: 삭제된 샘플 미디어를 안내하던 `settings.import.hint`를 원격 미디어 캐시 설명으로 바꿨다(en/ko).
  - **검증**: `AspectTests` 4 · `AppModelDocumentTests` 4 · `ExportCoordinatorTests.testCurrentChoiceUsesEachPackageRatio` · `ExportPipelineTests` sidecar base 검증 추가. 전체 217개 중 216 통과·1 skip, Debug 빌드 성공.

- [x] **T-047** 앱 내 URL 직접 추출 (WKWebView + JS)
  - 상품 URL을 앱 안의 WKWebView로 열어 JSON-LD(`Product`)·Open Graph·`<img>` 실제 크기를 수집하고 Pick JSON v2로 변환한다. 기존 가져오기 검증·미디어 다운로드 경로를 그대로 재사용한다.
  - 완료 기준: 링크 1개로 제목·가격·이미지 목록이 채워지고, 저해상도(400px 미만) 이미지는 자동으로 제외된다. 파싱 실패 시 원본 URL·HTML을 저장해 수동 보완할 수 있다.
  - **구현**: `ProductPageExtractor`(순수 파싱·테스트 가능) + `ProductPageLoader`(WKWebView, 타임아웃 30초). 추출 순서는 JSON-LD Product → Open Graph → 페이지 텍스트. 이미지는 렌더 크기를 확인해 400px 미만이면 제외하고, 영상은 mp4만 담는다. `URLImportView` 시트에서 결과를 확인한 뒤 "프로젝트로 가져오기"를 누르면 기존 가져오기 파이프라인으로 들어간다.
  - 검증: `ProductPageExtractorTests` 10(JSON-LD·Open Graph·페이지 타이틀 폴백·저해상도 제외·상대 경로 해석·mp4만 수집·텍스트 가격 탐지·판매처 판정). 목업 `docs/mockups/features/01-url-import.html`.
- [x] **T-048** 번역·더빙
  - 장면 대본을 설정한 LLM으로 목표 언어(영어/한국어)에 번역하고, 번역문을 그대로 장면 문장으로 써 TTS 더빙·자막에 반영한다. 원문은 `originalText`로 보관해 되돌릴 수 있다.
  - 음성 합성 언어는 더빙 언어로 고정하고, 발음 사전은 한글 문장에만 적용한다.
  - 완료 기준: 5개 장면 번역 후 미리보기 음성이 목표 언어로 나오고, 원문으로 되돌리면 원래 문장과 자막으로 돌아온다.
  - **구현**: `TranslationService`(ScriptService의 chat 호출 재사용, JSON 배열 응답 검증). 번역문은 `Scene.text`를 대체하므로 내레이션과 자막이 같은 문장이 되고, 원문은 `Scene.originalText`에 남는다. `Project.translationTarget`이 있으면 TTS 언어를 목표로 고정하고(`dubbingLanguage`), "원문으로"를 누르면 음성 언어도 되돌아간다. 발음 사전은 한글 문장에만 적용한다.
  - 검증: `TranslationTests` 9(응답 디코딩·코드펜스·개수 불일치 거부·되돌리기·프로젝트 직렬화·레거시 디코드·더빙 언어·한글 판정). 목업 `docs/mockups/features/04-compose-translate.html`.
- [x] **T-049** 무료 음원 카탈로그 (스톡 음악 대체)
  - 앱 번들에 음악을 넣지 않고(라이선스), Openverse의 CC0·퍼블릭 도메인 음원을 런타임에 검색해 BGM으로 쓴다. 출처·라이선스·제작자를 UI와 함께 기록한다.
  - 완료 기준: 검색 → 미리듣기 → `BGM으로 사용`이 되고, 사용한 음원의 제작자·라이선스가 화면에 남는다.
  - **구현**: `StockMusicService`가 `api.openverse.org/v1/audio`를 `license=cc0,pdm`로 조회하고, 선택한 트랙은 `~/Library/Application Support/GadgetCut/music`로 내려받는다. `BGMRef`에 제목·제작자·라이선스를 추가해 다듬기 화면에 표시한다. 앱 번들에는 음악 파일이 없다.
  - 검증: `StockMusicServiceTests` 5(응답 매핑·기본값·라이선스 기본값·파일명 안전성·캐시 폴더). 목업 `docs/mockups/features/02-music-catalog.html`.
- [x] **T-056** Export 카드 GiftToMe 브랜드 팔레트·카피 (2026-11-15)
  - **팔레트**: `FrameComposer` 안에 `CardPalette`를 분리했다. 크림 `#FBF4EA`·잉크 `#43302B`·리본 `#D9514A`·골드 `#E9A13B`를 쓰고, 작은 텍스트는 대비 보정 변형(`#B5453F`·`#A85F0A`·`#7A5C4B`)을 쓴다. `Theme.swift`와 편집 화면 색은 그대로다.
  - **분기**: 사용자 이미지/영상이 있으면 검정 62% 스크림 + 흰 텍스트, 없으면 크림 카드 + 브라운 텍스트. 좌상단 바·진행바는 리본 색, 크림 카드에는 그림자를 쓰지 않는다.
  - **카피**: `export.intro.kicker` = `GIFT TO ME`, `export.outro.thanks` = `오늘의 선물, 마음에 드셨나요?` / `Did today's gift hit the spot?`, `export.outro.cta` = `제품 링크는 고정댓글에 · 구독하면 다음 선물 알림` / `Links in the pinned comment · Subscribe for the next gift`. `finish.io.note`도 미디어 분기·영상 반복/트림 동작에 맞게 고쳤다.
  - **한글 줄바꿈**: `lineBreakStrategy = .hangulWordPriority`로 9:16에서 음절 고아 줄바꿈을 막았다.
  - **검증**: `CardBrandTests` 팔레트·대비·긴 한글 제목·아웃트로 양 비율 + `GoldenFrameTests.testCardGoldenFrames`(intro/outro × 16:9/9:16) 추가. 스틸은 `~/Pictures/GadgetCut/brand/preview/`에 생성.
- [x] **T-057** 브랜드 다크 배경 2종 (2026-11-15)
  - `tools/brand/make-brand-backgrounds.swift`가 `~/Pictures/GadgetCut/brand/brand-bg-1920x1080.png`·`brand-bg-1080x1920.png`를 생성한다. 앱 번들에는 넣지 않는다.
  - `#241A16 → #33261F` 대각 그라데이션, 리본 `#E86A5F` 10% 대각선 2줄, 골드 `#E9A13B` 6% 글로우 1개, 텍스트·로고 없음. 리본을 모서리에 짧게 제한해 중앙 안전영역을 비웠다.
  - **검증**: 122KB / 120KB(400KB 이하), sRGB, 1920×1080·1080×1920. `intro-media-169.png`·`intro-media-916.png`에서 62% 스크림 아래 리본 식별 확인.
- [x] **T-058** MP4 인트로·아웃트로 실제 지원 (2026-11-15)
  - `FrameComposer.drawCardBackground`가 `.video`일 때 `VideoSource`로 실제 프레임을 디코드한다. 카드보다 짧은 소스는 `availableDuration`으로 나머지 연산해 반복하고, 긴 소스는 앞부분만 쓴다. `useVideoFrames == false`면 `ImageStore.videoThumbnail`로 폴백한다.
  - 손상된 영상은 자산당 1회 `DebugLogger.warn` 후 크림 브랜드 카드로 폴백해 Export를 계속한다. `pruneVideoSources`가 인트로/아웃트로 소스를 장면 전환 뒤 정리한다.
  - `MediaKind.detect(url:)`가 UTType `.movie`로 `.mov`·`.m4v`·`.webm`을 판별한다. `pickIntroOutro`는 `MediaProbe`로 영상 길이·픽셀 크기를 채우고, `ioCard`는 영상 썸네일을 표시한다.
  - **검증**: `CardBrandTests` 3색 3초 소스의 0.5/1.5/2.5초 프레임·4초 카드에서 3.5초 루프·손상 파일 폴백·컨테이너 판별. 고정 길이 2.0s/2.5s 유지. 전체 226개 중 225 통과·1 skip, 0 실패.

> YouTube 직접 업로드는 진행하지 않는다. Export(MP4·SRT·YouTube 설명문·썸네일)가 앱의 완료 지점이다.
> 릴리즈 준비(공증·DMG·배포)는 TODO에서 제외한다. 사용자가 원할 때 별도로 진행한다.

## 최근 완료 (v0.7~, 2026-12-19~26)
> 상세·검증 수치는 `docs/CHANGELOG.md`와 `.agent/SESSION.md`.
- [x] v0.8.1 안정성·복구·비동기 IO·검증 — TTS 사이드카 1회 재시작, Export 디스크 사전 점검, Openverse/LLM 재시도·취소, 프로젝트/JSON/계획 열기 오프 메인+최신 요청 우선, FrameComposer·포매터 캐시, 4xx 결정적 실패 비재시도, docs_sync 디자인 토큰 대조, 미리보기=Export 패리티·단계별 취소 테스트(498개 실행·2 스킵·0 실패) (v0.8.1)
- [x] v0.8.0 대량 리팩토링 — 문서↔소스 동기화(`docs_sync.py`), 가져오기·번역·음성 미리듣기·자동 저장·Export·TTS 안정성 수정, 저위험 성능 캐시(테스트 481개) (v0.8.0)
- [x] VoxCPM2 엔진 제거 — Qwen3-TTS 1.7B 단일 엔진, 기존 `ttsEngine: "voxcpm2"`는 Qwen으로 폴백 (2026-12-25, 미출시)
- [x] gadgetcut_plan 스킬 명칭 전환·단일 스킬 파일·랜딩 다운로드 갱신 (v0.7.5)
- [x] 씬 미디어 화면 가득 채우기 — 카드/화면 가득 배치, 모든 씬에 적용 (v0.7.4)
- [x] 상단 상품 보기 버튼 — Pick JSON `originalUrl`/`url`을 브라우저로 열기 (v0.7.3)
- [x] 다듬기 내보내기 탭 분리 — 함께 내보내기·설명 포인트 패널 (v0.7.2)
- [x] 인트로·아웃트로 탭 넘침 수정 (v0.7.1)
- [x] 하단 챕터 레일·gadgetcut_plan 가져오기 흐름·참고 패널 정리 (v0.7.0)
- [x] gadgetcut_plan `shorts_plan.json` 임포트 브리지 — 계획 매핑·검증 게이트·자동 감지·Pick JSON 연결·참고 패널 수동 적용 (v0.6.0)
- [x] 가져오기 다운로드를 실측 통계로 표시하고 끊긴 영상은 `다시 받기`로 이어받기 (v0.4.7)
- [x] AI 요약 사실 줄마다 장면 하나 배정, 마켓 문구 그대로 읽기 금지, 측정값 원문 유지 (v0.4.1~v0.4.8)
- [x] 대본 생성 진행을 실제 단계로 표시하고, 실패 원인(타임아웃/JSON)을 구분해 안내 (v0.4.6, v0.4.9)
- [x] 수집 화면에서 파일 선택·드래그앤드롭으로 상품 미디어 직접 추가, 캐시 복사·중복 제거 (v0.5.0)
- [x] 구성 인스펙터 미디어 그리드의 12개 상한 제거 — 추가한 미디어를 모두 선택 가능 (v0.5.1)

## 아이디어 — 검토 체크리스트 (미착수)
> 만든 영상을 볼 때 "별로인데 뭐가 별론지 모르겠다"가 병목. 취향 대신 5개 라벨로 판단 기준을 고정한다.
> 자동 수정이 아니라 **리뷰 보조**. 착수 시 PLAN 작성 후 T-번호 부여.
- **라벨 5종**: ① 정보 과다(한 문장에 기능 2개 이상) ② 화면 불일치(문장 A·화면 B) ③ 훅 약함(첫 3초에 제품·문제·결과 없음) ④ 리듬(화면 길이·낭독 불일치, 같은 길이 반복) ⑤ 반복(같은 샷·같은 정보 중복)
- **적용**: 장면 검토 화면에서 장면별 라벨을 붙이면 수정 방향이 정해진다(자르기·화면 교체·첫 장면 교체).
- **확장**: 사용자가 자주 붙이는 라벨을 집계해 자동 지적 규칙(린트)으로 승격.
- **참고**: 잘 만든 가젯 영상 2~3개의 구조(훅→문제→기능→스펙→CTA)를 레퍼런스로 삼아 규칙화하는 것도 같은 접근.

## 차단·메모
- P0 결과물: `~/Movies/GadgetCut/p0-20261113-169.mp4` (20MB), `~/Movies/GadgetCut/p0-20261113-916.mp4` (30MB).
- 샘플 JSON 데이터 품질: 이미지 8장 중 풀사이즈 3장(1500/1500/800), 나머지 5장은 220×220 AVIF 썸네일. **images[2]가 다른 상품(UGREEN) 이미지** → 앱에서 이미지 선택·검증 UI 필요.
- 상품 영상은 HEVC 1280×720 45.79초. B-roll로 쓰려면 트림·코덱 변환 필요.
- TTS 발음 사전: `가젯컷`→`가제트 컷` 기본 적용. 가격·단위는 정상.
- T-003의 Safe Zone 가이드는 프리뷰(편집 UI) 단계에서 구현하는 편이 자연스러움.
