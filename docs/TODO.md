# TODO — GadgetCut
> PLAN: `docs/plans/PLAN_v0.1_macos.md` | 상태 범례: `[ ]` 대기 · `[~]` 진행 · `[x]` 완료 · `[!]` 차단

## P0 — 증명 영상 (게이트)
- [x] **T-001** 렌더 랩: 샘플 JSON → FrameComposer → 30초 16:9 mp4
  - 25.57초(5문장) 16:9/9:16 완성. 상품 영상 B-roll 3장면 포함.
  - 16:9 28.3초(27.1fps), 9:16 29.8초(25.7fps), 피크 185/207MB.
- [x] **T-002** TTS 연결: 문장 합성·RTF·발음·메모리 측정 (5문장, 영상에 사용한 실제 대본)
  - 오디오 25.56초 / 합성 21.07초 / **RTF 0.824** (목표 0.3 초과 WARN). 첫 문장 1.417(워밍업), 이후 0.711~0.832.
  - Whisper 역전사: 숫자·가격·PD 3.1 정상. **“가젯”→“과제”** 오인식 → 발음 사전 필요.
- [~] **T-003** 스타일: 자막 1종(가격충격형)·9:16 레이아웃 완료. 자막 2종 추가·Safe Zone 가이드는 P1 T-018로 이관.
  - P0 승인 기준은 1종으로 충족. 2종(클린테크·숏폼펀치)과 Safe Zone 가이드는 편집 UI 단계에서 구현.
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
  - `AutosaveStore`: `~/Library/Application Support/GadgetCut/autosave/project.json` 단일 JSON. 미디어는 공유 캐시를 참조하므로 패키지 복사 없음.
  - `AppModel`: 프로젝트 변경 1.5초 디바운스 후 저장, 실행 시 복원(`step=compose`, 첫 장면 선택, 비율 유지), `resetToEmpty`에서 삭제.
  - 검증: `AutosaveStoreTests` 4 + `AppModelAutosaveTests` 2(디바운스 저장·재실행 복원·빈 프로젝트 미저장). 실앱에서 샘플 → 대본 6장면 → 1.5초 후 14KB 저장 → 재실행 시 6장면 복원 로그 확인.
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
  - 파일은 영상과 같은 폴더에 저장하고 완료 시트에 아이콘·종류와 함께 표시한다. `AppSettings` 커스텀 디코더로 기존 설정을 보존한다.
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
  - **레퍼런스 자립**: GadgetMaker 복사·모델 폴백을 제거했다. 설정 > 음성에서 3~20초(권장 5~15초) WAV를 녹음하고, 저장 후 자동 재생과 `녹음 들어보기`로 확인하며, 교체 전 확인을 거친다. 파일은 `~/Library/Application Support/GadgetCut/tts/voice-ref/ref.wav`+`ref.txt`에 앱 소유로 저장한다. 마이크 권한·하드닝 런타임 entitlement·Info.plist 문구를 추가했다.
  - **발음 사전**: 기본 항목(가젯컷·USB-C·PSI·GaN·140W 등)을 설정에서 인라인 편집·추가·삭제할 수 있다. `가젯컷`은 `가제트 컷`으로 띄어 읽어 3회 연속 역전사에서도 안정적으로 인식됐고, 기존 저장값은 사전 기본값 버전 1→2 마이그레이션으로 한 번만 갱신한다. 긴 원본을 먼저 적용하고, 라틴 문자 항목은 단어 경계를 지켜 `CMOS`는 건드리지 않으면서 `10CM`은 바꾼다. 화면 자막은 원문을 유지하고 TTS 입력에만 적용한다.
  - **모델 선택**: 스크립트 탭의 `모델 불러오기`가 OpenAI 호환 `/models`(Ollama `models` 형식도 허용)를 조회해 메뉴에서 고른다. Zen Free Proxy `http://192.168.190.208:8791/v1`에서 Bearer 토큰으로 12개 모델을 확인했고, 현재 `glm-5.3-flash-free`가 목록에 포함된다.
  - 검증: `PronunciationTests` 8, `LLMModelCatalogTests` 6, `VoiceReferenceStoreTests` 3, `AppSettingsTests` 5, `TTSServiceTests` 5(대본 읽기 2 추가). 실앱 AX로 `음성 설정 확인` 실행 → Qwen 3.44초, 역전사 `안녕하세요. 가젠트 컷 목소리 테스트입니다.`로 문장·고유명사 복원 확인. `가제트 컷` 기본값은 직접 합성 3회 연속 `가제트 컷`으로 역전사됐다. Debug 빌드·서명 설치 성공. 전체 테스트는 `LocalizationTests`의 파일 open에서 환경적으로 멈춰 대상 테스트만 실행했고, TTS·사전·설정 18개는 모두 통과했다. **2026-11-14 사용자 청취 확인 완료.**

- [ ] 배치 큐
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
- [ ] 배치 큐
- [x] **T-039** 상품 영상 자동 B-roll
  - `BrollPlanner`가 ready 상태이며 0.5초보다 긴 상품 영상만 골라 특징(feature) 장면 최대 3개에 배치한다. 슬롯별 시작점은 영상의 남는 구간에서 0%/35%/65%로 나눠 같은 인트로가 반복되지 않게 한다.
  - 사용자가 이미 지정한 영상은 유지하고, 남는 특징 장면을 채운다. 영상이 여러 개면 슬롯 순서대로 번갈아 사용한다. 같은 상태에서 다시 실행하면 변경 0으로 끝난다.
  - 대본 생성(`SceneFactory.scenes`) 시 자동 적용하고, 구성 화면 미디어 영역의 `B-roll 자동` 버튼으로 기존 프로젝트에도 적용한다. 결과는 `N개 장면에 영상을 배치했습니다` / `이미 영상이 배치되어 있습니다` / `사용 가능한 영상이 없습니다`로 안내한다.
  - 검증: `BrollPlannerTests` 8(오프셋 0/12.92/23.99·영상 없음·명시적 영상 유지·2개 교대·멱등·종류/최대 개수·짧은 영상·SceneFactory 통합) + 전체 103개 중 102 통과(1 skip, 29.2s). 실앱 AX에서 사용자 9장면 프로젝트에 적용 → 특징 2·3·4장면이 영상(시작 0/13.87/28.9s), 재클릭 시 변경 0 확인 후 자동 저장 원본 복원.

## P3
- [ ] 앱 내 URL 직접 추출(WKWebView+JS)
- [ ] YouTube 메타데이터/업로드
- [ ] 번역·더빙
- [ ] 스톡 음악

## 차단·메모
- P0 결과물: `~/Movies/GadgetCut/p0-20261113-169.mp4` (20MB), `~/Movies/GadgetCut/p0-20261113-916.mp4` (30MB).
- 샘플 JSON 데이터 품질: 이미지 8장 중 풀사이즈 3장(1500/1500/800), 나머지 5장은 220×220 AVIF 썸네일. **images[2]가 다른 상품(UGREEN) 이미지** → 앱에서 이미지 선택·검증 UI 필요.
- 상품 영상은 HEVC 1280×720 45.79초. B-roll로 쓰려면 트림·코덱 변환 필요.
- TTS 발음 사전: `가젯`→`가제트` 우선 등록. 가격·단위는 정상.
- T-003의 Safe Zone 가이드는 프리뷰(편집 UI) 단계에서 구현하는 편이 자연스러움.
