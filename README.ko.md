# GadgetCut

**가젯 영상, 뚝딱.**

상품 JSON 하나로, 내 목소리와 내 자막 스타일이 적용된 가젯 소개 영상을 만드는 macOS 앱입니다. 16:9와 9:16을 같은 프로젝트에서 뽑습니다.

[English](README.md) · [랜딩 페이지](https://ethanlee-mac.github.io/GadgetCut/) · [v0.7.5 다운로드](https://github.com/ethanlee-mac/GadgetCut/releases/tag/v0.7.5)

> **상태: v0.7.5.** 가져오기 → 대본 → 목소리 → 미리보기 → 16:9/9:16 Export까지 전체 파이프라인이 동작합니다. Pick JSON v2 가져오기, 선택적 `gadgetcut_plan` `shorts_plan.json` 계획 가져오기, Qwen3-TTS 로컬 내레이션, 쇼핑 템플릿·정보형 레이아웃·썸네일 스튜디오·전환 SFX, 하단 챕터 레일, 상단 `상품 보기` 버튼이 포함되어 있습니다. 남은 항목은 [TODO](docs/TODO.md), 전체 이력은 [CHANGELOG](docs/CHANGELOG.md)에 있습니다.

## 기능

- Pick JSON v2 상품 JSON 가져오기(제목·가격·이미지·영상·스펙·설명)
- 상품 링크만 넣으면 앱 안에서 페이지를 열어 정보를 추출(T-047)
- 선택적 `gadgetcut_plan` `shorts_plan.json` 계획 가져오기 — 장면 대사·길이·레이아웃과 참고용 훅/CTA/설명 포인트를 프로젝트로 변환
- 수집 화면에서 이미지·동영상 직접 추가 — 파일 선택, 드래그앤드롭, 브라우저 페이지에서 드래그
- JSON 2~10개로 Top N 라운드업 조립 — 순위별 한 프로젝트(T-040)
- OpenAI 호환 프로바이더로 장면 기반 대본 생성
- 대본 번역·더빙(원문 보관, 한 번에 되돌리기)(T-048)
- Qwen3-TTS + 내 목소리 레퍼런스로 로컬 내레이션 합성
- 문장·장면 순서·미디어·길이 편집 — 타임라인 UI 없이
- 프리뷰에서 자막 스타일·위치 직접 편집(16:9/9:16 별도)
- 프리뷰 세이프 존 가이드 토글, 설정에서 여백 2~12% 조절
- Gift to Me 브랜드 인트로/아웃트로 카드, 이미지·MP4 배경(자동 반복·트림; T-056~T-058) · BGM 자동 덕킹 · Openverse 공개 도메인 무료 음원(T-049)
- `~/Documents/GadgetCut` 프로젝트 라이브러리와 프로젝트별 문서 창(T-052)
- 전역 내보내기 큐 — 내보내는 동안 다른 프로젝트 편집(T-043/T-053)
- YouTube·Shorts용 1080p30 MP4 Export + SRT·YouTube 설명문·썸네일(T-034/T-042)
- 쇼핑 템플릿(훅→특징→증거→가격→CTA)과 훅/CTA 변형 매트릭스 Export
- 정보형 레이아웃 4종(스펙 카드·기능 체크·수치 강조·2줄 훅)
- 썸네일 스튜디오(1080×1920, 3변형)와 장면 전환 SFX·비트 스냅
- 모든 장면 하단 챕터 레일(번호·키워드 칩·10분할 진행) — 미리보기와 Export 동일 렌더러
- 상단 `상품 보기` 버튼으로 실제 상품 페이지 열기(Pick JSON `originalUrl`/`url`)
- 기호 읽기 설정 — 금액(`USD 8.11` → `8.11 달러`)·치수를 음성에서만 변환, 대본·자막은 원문 유지

## 첫 실행 준비

GadgetCut은 외부 엔진·모델을 번들에 넣지 않습니다. 한 번만 준비하면 모든 프로젝트가 재사용합니다.

1. **음성 모듈(로컬 내레이션에 필수).** GadgetCut 소유 Python 환경(`~/Library/Application Support/GadgetCut/tts/venv`)에 MLX-Audio와 [Qwen3-TTS 12Hz 1.7B Base(bf16, MLX)](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16)(데모 영상에 쓴 음성 모델)를 설치합니다. 앱이 흔한 경로를 자동 탐색하며, 설정에서 모델·venv·ffmpeg 경로를 직접 지정할 수 있습니다. 설정 → 음성에서 3~20초(권장 5~15초) 목소리 레퍼런스를 녹음·교체합니다. 데모 영상의 음성 레퍼런스는 제작자가 자기 목소리로 직접 녹음했습니다. macOS `say`는 복제 없는 폴백 음성으로 쓸 수 있습니다.
2. **AI 프로바이더(대본 생성에 필수).** 설정 → 대본에서 OpenAI 호환 프로바이더의 base URL·모델 이름·API 키를 연결합니다. 키는 Keychain에 저장되고 로그·디버그 패널에서 마스킹됩니다.
3. **상품 JSON / gadgetcut_plan.** Pick JSON v2는 필수입니다. `gadgetcut_plan` `shorts_plan.json` 계획은 선택 사항이며, `gadgetcut_plan`이나 브라우저 유저스크립트 없이도 앱이 동작합니다. 샘플 Pick JSON, [`gadgetcut_plan` 스킬](https://ethanlee-mac.github.io/GadgetCut/downloads/gadgetcut_plan.md), [Pick JSON 브라우저 유저스크립트](https://ethanlee-mac.github.io/GadgetCut/downloads/gadgetmaker-pick.user.js)는 [랜딩 페이지](https://ethanlee-mac.github.io/GadgetCut/)에서 내려받을 수 있습니다.
4. **프로젝트 시작.** JSON을 가져오고(선택적으로 계획 연결) 대본 → 음성 → 미리보기 → Export 순서로 진행합니다.

## 설계 원칙

- **대본이 곧 타임라인.** 1문장 = 1장면 카드.
- **미리보기 = Export.** 같은 프레임 렌더러를 사용.
- **로컬 우선.** 목소리·미디어·렌더가 맥 안에서 끝남.
- **좁은 범위.** 범용 영상 편집기가 아님.

## 요구 사항

- macOS 26 이상, Apple Silicon
- Xcode 26+ (빌드)
- 선택 외부 엔진(번들 아님): MLX-Audio + Qwen3-TTS 1.7B(로컬 목소리 복제), ffmpeg, OpenAI 호환 프로바이더

## 다운로드

[GitHub Releases](https://github.com/ethanlee-mac/GadgetCut/releases/tag/v0.7.5)에서 `GadgetCut-0.7.5.dmg`를 받으세요.

> **서명 안내:** v0.7.5 DMG는 Apple Development 인증서로 서명했고 공증하지 않았습니다. 첫 실행 시 앱을 우클릭해 **열기**를 선택하거나 시스템 설정 → 개인정보 보호 및 보안에서 허용하세요.

## 빌드

```sh
brew install xcodegen   # 최초 1회
./build_and_run.sh      # 프로젝트 생성 → 빌드 → ~/Applications 설치 → 실행
```

`./tools/install.sh`는 기존 Xcode 프로젝트로 빌드·`~/Applications/GadgetCut.app` 설치만 합니다(실행 안 함). `./build_and_run.sh --no-launch`는 프로젝트 생성·빌드·설치만 하고, `NO_SIGN=1 ./build_and_run.sh`는 로컬용 무서명 빌드입니다. macOS 26+ Apple Silicon을 대상으로 합니다.

## 문서

- [랜딩 페이지](https://ethanlee-mac.github.io/GadgetCut/)
- [PRD](docs/PRD.md)
- [계획 v0.1](docs/plans/PLAN_v0.1_macos.md)
- [계획 v0.2 경쟁 기능](docs/plans/PLAN_v0.2_competitive_features.md)
- [가져오기 형식](docs/IMPORT.md)
- [대본 생성](docs/SCRIPT.md)
- [디자인 시스템](docs/DESIGN.md)
- [외부 인터페이스](docs/api/README.md)
- [`gadgetcut_plan` 스킬](docs/skills/gadgetcut_plan.md)
- [변경 이력](docs/CHANGELOG.md)
- [TODO](docs/TODO.md)

## 라이선스

MIT. 무료.

## 고지

GadgetCut은 AliExpress·Amazon·eBay·YouTube 및 어떤 마켓과도 제휴 관계가 없습니다. 상품 이미지·영상의 권리는 원권리자에게 있으며, 사용한 미디어의 권리와 책임은 사용자에게 있습니다. 제휴 링크를 사용하면 영상 설명란에 고지해 주세요.
