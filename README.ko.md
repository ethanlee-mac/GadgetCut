# GadgetCut

**가젯 영상, 뚝딱.**

상품 JSON 하나로, 내 목소리와 내 자막 스타일이 적용된 가젯 소개 영상을 만드는 macOS 앱입니다. 16:9와 9:16을 같은 프로젝트에서 뽑습니다.

[English](README.md)

> **상태: v0.1 진행 중.** 가져오기 → 대본 → 목소리 → 미리보기 → 16:9/9:16 Export까지 전체 파이프라인이 동작합니다. 영상 프레임 미리보기와 장면별 시작점 조절도 포함되어 있습니다. 남은 개선 항목은 [TODO](docs/TODO.md)에 정리해 두었습니다(golden frames, TTS 속도).

## 기능

- 상품 JSON 가져오기(제목·가격·이미지·영상·스펙·설명)
- 상품 링크만 넣으면 앱 안에서 페이지를 열어 정보를 추출(T-047)
- OpenAI 호환 프로바이더로 장면 기반 대본 생성
- 대본 번역·더빙(원문 보관, 한 번에 되돌리기)(T-048)
- Qwen3-TTS 또는 VoxCPM2 + 내 목소리 레퍼런스로 로컬 내레이션 합성
- 문장·장면 순서·미디어·길이 편집 — 타임라인 UI 없이
- 프리뷰에서 자막 스타일·위치 직접 편집(16:9/9:16 별도)
- 인트로/아웃트로, BGM 자동 덕킹 · 공개 도메인 무료 음원(T-049)
- `~/Documents/GadgetCut` 프로젝트 라이브러리와 프로젝트별 문서 창(T-052)
- 전역 내보내기 큐 — 내보내는 동안 다른 프로젝트 편집(T-043/T-053)
- YouTube·Shorts용 1080p30 MP4 Export

## 설계 원칙

- **대본이 곧 타임라인.** 1문장 = 1장면 카드.
- **미리보기 = Export.** 같은 프레임 렌더러를 사용.
- **로컬 우선.** 목소리·미디어·렌더가 맥 안에서 끝남.
- **좁은 범위.** 범용 영상 편집기가 아님.

## 요구 사항

- macOS 26 이상, Apple Silicon
- Xcode 26+ (빌드)
- 선택: Qwen3-TTS 1.7B 또는 VoxCPM2-8bit + MLX-Audio(로컬 목소리 복제). 없으면 macOS `say` 폴백

## 빌드

```sh
brew install xcodegen   # 최초 1회
./build_and_run.sh      # 빌드 → ~/Applications 설치 → 실행
```

`--no-launch`는 빌드·설치만, `NO_SIGN=1`은 로컬용 무서명 빌드입니다. macOS 26+ Apple Silicon을 대상으로 합니다.

## 문서

- [PRD](docs/PRD.md)
- [계획 v0.1](docs/plans/PLAN_v0.1_macos.md)
- [디자인 시스템](docs/DESIGN.md)
- [TODO](docs/TODO.md)

## 라이선스

MIT. 무료.

## 고지

GadgetCut은 AliExpress·Amazon·eBay·YouTube 및 어떤 마켓과도 제휴 관계가 없습니다. 상품 이미지·영상의 권리는 원권리자에게 있으며, 사용한 미디어의 권리와 책임은 사용자에게 있습니다. 제휴 링크를 사용하면 영상 설명란에 고지해 주세요.
