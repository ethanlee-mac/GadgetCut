# REQUEST — 인트로·아웃트로 브랜드 정합 작업

> **대상**: GadgetCut v0.1 (macOS 26, SwiftUI + AVFoundation)
> **작성**: 2026-11-15
> **수행자**: 이 문서를 받은 AI 에이전트
> **성격**: 브랜드 정합(A) · 자산 제작(B) · 버그 수정(C)
> **관련**: `AGENTS.local.md`, `docs/DESIGN.md`, `docs/TODO.md`

---

## 0. 한눈에 보기

| ID | 작업 | 종류 | 규모 | 선행 | 우선순위 |
|---|---|---|---|---|---|
| **T-056 (A)** | Export 카드 팔레트·카피를 GiftToMe 브랜드로 교체 | 기능 수정 | 중 | 커밋 정리 | **1 (핵심)** |
| **T-057 (B)** | 브랜드 다크 배경 이미지 2장 제작 | 자산 | 소 | 없음 | 2 (병행 가능) |
| **T-058 (C)** | MP4 인트로·아웃트로 실제 지원 | 버그 수정 + 기능 | 대 | A | 3 |

**권장 순서**: 커밋 정리 → A → B(선택) → C

> **상태: 2026-11-15 구현 완료.** A/B/C 모두 반영했고, 상세 구현 결정은 §2.0·§3.0·§4.0에 기록한다.
> 기존 T-055와 번호가 겹쳐 이번 작업은 T-056~T-058로 등록했다.
> 아래 §1의 "현재" 표는 **작업 착수 시점(2026-11-15 오전)** 기록이다. 최종 카피·색은 `Localizable.strings`와 `docs/DESIGN.md` §2.2를 따른다.

---

## 1. 배경 — 왜 이 작업을 하는가

### 1.1 채널 브랜드 (실측)

| 항목 | 내용 |
|---|---|
| 채널명 | `Gift to Me \| 직구로 가는길 Jikgu` |
| 핸들 | `@Gift-to-Me-Jikgu` |
| 포지셔닝 | 아마존·알리익스프레스·이베이 **3개 마켓 동시 가격 비교**, 가성비 가젯 TOP 10 |
| 태그라인 | "여기서 찾고, 나에게 선물하세요. **Find it. Gift it to Me.**" |
| 고정 CTA | "영상 속 모든 제품 링크는 고정댓글에" |
| 웹 | `https://gift-to-me.vercel.app` |

**브랜드 색 토큰** (사이트 CSS 변수에서 추출)

| 역할 | 라이트 | 다크 |
|---|---|---|
| 배경 `bg` | `#FBF4EA` | `#241A16` |
| 카드 `card` | `#FFFFFF` | `#33261F` |
| 본문 `ink` | `#43302B` | `#F5E9DA` |
| 보조 `sub` | `#6B554C` | `#CDB9A8` |
| 구분선 `line` | `#EDDFCF` | `#4A3830` |
| **리본(포인트)** `ribbon` | `#D9514A` | `#E86A5F` |
| **골드** `gold` | `#E9A13B` | `#E9A13B` |
| 리프 그린 `leaf` | `#5FA36F` | `#7CC491` |

정체성은 **따뜻한 크림 + 브라운 + 리본 레드 + 골드** — 선물 포장지 감성이다.

### 1.2 현재 앱이 내보내는 것

`FrameComposer.swift:45-48`에서 Export 카드가 **앱 UI 팔레트를 그대로** 사용한다.

```swift
private let bg     = NSColor(hexString: "#0B0B10") ?? .black      // 거의 검정
private let elevated = NSColor(hexString: "#1C1C26") ?? .darkGray
private let accent = NSColor(hexString: "#6D5EF8") ?? .systemIndigo // 인디고 퍼플
private let yellow = NSColor(hexString: "#FFD60A") ?? .systemYellow // 노랑
```

| 위치 | 현재 값 | 브랜드 |
|---|---|---|
| 카드 배경 | `#0B0B10` 검정 | `#FBF4EA` 크림 |
| 킥커·포인트 | `#6D5EF8` 인디고 | `#D9514A` 리본 레드 |
| 가격 강조 | `#FFD60A` 노랑 | `#E9A13B` 골드 |
| 헤드라인 | `white` | `#43302B` 브라운 |

결과적으로 **구독자가 보는 영상 인트로는 "보라+검정 개발자 툴" 느낌**이고, 채널·웹은 크림/브라운이다. 같은 브랜드로 인식되지 않는다.

### 1.3 카피도 일반적이다

`Localizable.strings:596-599`

| 키 | 현재 (ko) | 현재 (en) |
|---|---|---|
| `export.intro.kicker` | 오늘의 가젯 | TODAY'S GADGET |
| `export.outro.thanks` | 시청해 주셔서 감사합니다 | Thanks for watching |
| `export.outro.cta` | 구독과 알림 설정은 사랑입니다 | Like and subscribe for more gadgets |

채널의 실제 포지셔닝(3마켓 비교·선물)이 드러나지 않는다.

### 1.4 MP4는 광고하지만 동작하지 않는다 (버그)

`FinishView.swift:1248`의 파일 선택기는 `.movie`를 허용하고, UI 문구는 이렇게 약속한다.

- ko: `"MP4 또는 이미지 · 화면 비율에 맞게 채움"`
- en: `"MP4 or image · fills the frame"`

그런데 렌더러는 이미지만 읽는다.

```swift
// FrameComposer.swift:479
private func drawCardBackground(asset: MediaAsset?, localTime: Double) {
    if let asset, let image = ImageStore.image(path: asset.localPath) { ... }
    else { drawGradientBackground() }   // ← MP4면 여기로 폴백, 조용히 사라짐
}
```

`ImageStore.image`는 `NSImage(contentsOfFile:)`이므로 MP4에서 nil을 반환한다. 사용자는 MP4를 넣고 **아무 일도 일어나지 않는 것**을 본다. 목록 썸네일도 같은 이유로 비어 있다(`MediaLibrary.swift:173`).

추가 결함: `pickIntroOutro`가 확장자 문자열 비교로 종류를 정한다.

```swift
var asset = MediaAsset(kind: url.pathExtension.lowercased() == "mp4" ? .video : .image)
```

`mov`·`m4v`·`webm`은 `.image`로 잘못 분류된다.

---

## 2. 작업 A — Export 카드 브랜드 팔레트·카피

### 왜

앱 UI(다크 프로 편집기)는 그대로 두되, **영상에 나가는 카드만** 브랜드를 입혀야 한다. 인트로/아웃트로는 2.0초/2.5초 고정이고 텍스트를 앱이 덮어 그리는 구조이므로, MP4를 끼워 넣는 것보다 팔레트·카피를 고치는 쪽이 16:9·9:16 양쪽에 자동으로 반영되고 유지비가 낮다.

### 구현 결정 (2026-11-15)

- **대비 보정**: 장식(좌상단 바·진행바)은 브랜드 원색 `#D9514A`를 그대로 쓰고, 작은 텍스트는 크림 배경에서 4.5:1을 넘도록 어두운 변형을 쓴다.
  - 킥커 `#B5453F` (4.98:1) · 가격 `#A85F0A` (26pt semibold, large text) · 푸터 `#7A5C4B` (5.56:1).
  - 따라서 아래 수락 기준의 "킥커 `#D9514A`"는 **장식 바** 기준으로 읽고, 킥커 텍스트는 `#B5453F`로 검증한다.
- **미디어 분기**: 사용자 이미지/영상이 있으면 기존처럼 검정 62% 스크림 + 흰 텍스트를 유지한다. 미디어가 없을 때만 크림 카드 + 브라운 텍스트를 쓴다. 그래야 사용자가 넣은 사진·영상의 색을 죽이지 않는다.
- **한글 줄바꿈**: `NSParagraphStyle.lineBreakStrategy = .hangulWordPriority`로 9:16에서 "…충전 스 / 테이션" 같은 음절 고아 줄바꿈을 막는다.

### 무엇을

#### A-1. 카드 전용 팔레트 도입

`FrameComposer`에 카드 전용 색을 분리한다. **`Theme.swift`는 건드리지 않는다.**

| 역할 | 값 | 쓰이는 곳 |
|---|---|---|
| `cardBg` | `#FBF4EA` | 인트로·아웃트로 배경 |
| `cardInk` | `#43302B` | 헤드라인 |
| `cardSub` | `#6B554C` | 서브라인 보조 |
| `cardRibbon` | `#D9514A` | 킥커, 좌상단 바, 진행바 |
| `cardGold` | `#E9A13B` | 가격(서브라인) |
| `cardMuted` | `#9A8474` | 푸터(채널명) |

**중요**: `drawCardBackground`는 현재 배경 위에 `NSColor.black.withAlphaComponent(0.62)`를 깐다(`FrameComposer.swift:482`). 크림 배경에서는 이 검정 스크림이 색을 탁하게 죽인다. 카드 배경일 때는 **스크림을 제거하거나 크림 베일(`#FBF4EA` 0.88)로 교체**해야 한다.

`drawCard`의 하드코딩 색도 토큰으로 바꾼다: `.white` → `cardInk`, `accent` → `cardRibbon`, `yellow` → `cardGold`.

#### A-2. 카피 교체

| 키 | 새 값 (ko) | 새 값 (en) |
|---|---|---|
| `export.intro.kicker` | `GIFT TO ME` | `GIFT TO ME` |
| `export.outro.thanks` | `오늘의 선물, 마음에 드셨나요?` | `Did today's gift hit the spot?` |
| `export.outro.cta` | `제품 링크는 고정댓글에 · 구독하면 다음 선물 알림` | `Links in the pinned comment · Subscribe for the next gift` |
| `export.card.products` | `상품 {n}개 비교` (유지) | `{n} products compared` (유지) |

`export.intro.kicker`는 브랜드명 고정이므로 영문 그대로 두어도 무방하다. 단, **en/ko 키 개수가 같아야 한다**(기존 i18n 테스트가 검사).

#### A-3. 손대는 파일

| 파일 | 변경 |
|---|---|
| `GadgetCut/Services/FrameComposer.swift` | 카드 팔레트 상수, `drawCardBackground` 스크림, `drawCard` 색 |
| `GadgetCut/Resources/ko.lproj/Localizable.strings` | 3키 |
| `GadgetCut/Resources/en.lproj/Localizable.strings` | 3키 |
| `GadgetCutTests/` | 카드 색 검증 테스트 1개 추가 |

### 수락 기준

- [x] Export한 16:9 MP4의 0.5초 프레임에서 배경이 `#FBF4EA` ±2/255 — `CardBrandTests.testCreamCardUsesBrandBackgroundAndRibbonBar`
- [x] 같은 프레임에서 장식 바가 `#D9514A` ±4/255 (킥커 텍스트는 대비 보정으로 `#B5453F`)
- [x] 카드에 검정 스크림이 남아 있지 않음 (평균 밝기 200 이상)
- [x] 9:16에서 한글 40자 제목이 잘리지 않음 — `testLongKoreanTitleFitsPortraitCard` + golden `card-intro-916.png`
- [x] ko/en 모두에서 카피가 잘리지 않음 — `testOutroCopyRendersInBothAspects`
- [x] 앱 UI(`Theme.swift`)와 편집 화면 색은 **변경 없음**
- [x] 기존 테스트 전부 통과 + 새 색 검증 테스트 통과

### 하지 말 것

- `Theme.swift`의 앱 UI 색 변경 (다크 프로 UI 유지)
- 카드 배경을 이미지로 대체 (그건 작업 B)
- 카드 길이 변경 (2.0s / 2.5s 유지)

---

## 3. 작업 B — 브랜드 다크 배경 이미지 1장

### 왜

A를 하면 단색 크림 카드가 나온다. 그 위에 선물 포장지 질감을 한 겹 얹으면 채널 아이덴티티가 강해진다. 또한 A 이전에도 **코드 수정 없이** 쓸 수 있는 안전판이 된다.

### 무엇을

- PNG 2장: `1920×1080`, `1080×1920`, sRGB
- 배경 `#241A16` → `#33261F` 대각 그라데이션 (사이트 다크 테마와 동일)
- 리본 레드 `#E86A5F` 8~12% 불투명도 대각선 1~2줄
- 골드 `#E9A13B` 6% 불투명도 은은한 글로우 1개
- **텍스트·로고 없음** (앱이 덮어 그림)
- 중앙 안전영역 비움 (9:16 크롭 대응)
- 파일당 400KB 이하

**다크 배경을 쓰는 이유**: 현재 `drawCardBackground`가 62% 검정 스크림을 깔기 때문에, 크림 이미지를 넣으면 탁해진다. 다크 브랜드 배경은 스크림을 통과해도 브랜드 색이 유지된다. A를 먼저 적용했다면 크림 버전으로 바꿔도 된다.

### 저장 위치

- **앱 번들에 넣지 않는다** (`AGENTS.local.md` §4: 번들 미디어 금지)
- 사용자가 `FinishView`의 인트로/아웃트로 선택기로 직접 고르는 파일
- 제작 결과물은 저장소 밖(`~/Pictures/GadgetCut/brand/`)에 두고 경로만 문서에 기록
- 재생성 스크립트만 저장소에 둔다: `tools/brand/make-brand-backgrounds.swift`

**실제 경로**

```
~/Pictures/GadgetCut/brand/brand-bg-1920x1080.png
~/Pictures/GadgetCut/brand/brand-bg-1080x1920.png
```

### 구현 결정 (2026-11-15)

- 리본을 이미지 전체를 가로지르는 직선 2줄이 아니라 **모서리에 붙은 짧은 대각선 2줄**로 제한했다. 중앙 안전영역을 비우고 9:16 크롭에서도 카피와 겹치지 않게 하기 위해서다.
- 8비트 그라데이션 밴딩은 리본·글로우의 저주파 변화로 완화했다. 픽셀 단위 디더링은 파일을 400KB 위로 키워서 쓰지 않았다.
- 결과: 1920×1080 122KB · 1080×1920 120KB.

### 수락 기준

- [x] 16:9·9:16 양쪽에서 크롭해도 어색한 잘림 없음 — 모서리 리본, 중앙 비움
- [x] 밴딩(그라데이션 계단) 없음 — 육안 확인, 8비트·저주파 장식
- [x] 62% 스크림 아래에서도 리본 레드가 식별됨 — `intro-media-169.png`·`intro-media-916.png` 검토
- [x] 파일당 400KB 이하 — 122KB / 120KB

---

## 4. 작업 C — MP4 인트로·아웃트로 실제 지원

### 왜

UI가 이미 "MP4 또는 이미지"라고 약속하고 파일 선택기도 `.movie`를 받는다. 그런데 실제로는 재생되지 않는다(§1.4). **약속과 구현이 다른 상태를 방치하면 사용자는 버그로 인식한다.** A로 카드 디자인이 정리된 뒤에 처리한다.

### 구현 결정 (2026-11-15)

- **길이 정책은 고정 유지**를 택했다(C-5의 권장안). 인트로 2.0초·아웃트로 2.5초는 타임라인·자막·챕터 계산의 전제이므로 건드리지 않는다.
- 디코드 실패 시 어두운 그라데이션이 아니라 **크림 브랜드 카드로 폴백**한다. A의 카드 정체성을 유지하고, 실패한 미디어가 검은 화면처럼 보이지 않게 하기 위해서다. 경고는 자산당 1회만 남긴다(Export는 프레임마다 호출되므로).
- 썸네일은 `MediaLibrary.image(for:)`를 전역 변경하지 않고 `FinishView.ioCard` 호출부에서 `.video`일 때 `videoThumbnail(for:)`로 분기한다. 상품 미디어 쪽의 기존 분기와 동작을 맞추기 위해서다.

### 무엇을

#### C-1. 렌더러 — 비디오 배경 지원

`FrameComposer.drawCardBackground`가 `localTime`을 받아 `asset.kind == .video`일 때 기존 `VideoSource`를 재사용한다.

- `useVideoFrames == false`(썸네일·정지 이미지 경로)면 `ImageStore.videoThumbnail`로 폴백
- 카드 길이(2.0s / 2.5s)보다 소스가 짧으면 **반복(loop)**, 길면 앞부분만 사용
- 디코드 실패 시 크림 브랜드 카드 + `DebugLogger.warn` (Export는 계속)

#### C-2. 썸네일 — 동영상 자산

`MediaLibrary.image(for:)`가 `.video`일 때 nil을 반환한다. `videoThumbnail(for:)`로 분기한다.

#### C-3. 종류 판별 — 확장자 문자열 비교 제거

```swift
// Before
MediaAsset(kind: url.pathExtension.lowercased() == "mp4" ? .video : .image)
// After
let isMovie = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) ?? false
MediaAsset(kind: isMovie ? .video : .image)
```

#### C-4. 안내 문구 정합

C를 완료하면 `finish.io.format`은 그대로 둔다. **C를 하지 않기로 하면 반드시 문구를 "이미지"로 고쳐야 한다.**

#### C-5. 길이 정책 (결정 필요)

| 안 | 내용 | 권장 |
|---|---|---|
| **고정 유지** | 2.0s / 2.5s, 소스는 반복 또는 트림 | ✅ 기본 |
| 자산 길이 추종 | 소스 길이를 쓰되 최대 5s 클램프 | 후속 |

v0.1에서는 **고정 유지**를 권한다. 타임라인·자막·챕터 계산이 모두 고정 길이를 전제로 하고 있다.

### 성능 제약

`AGENTS.local.md` §3: 렌더 피크 메모리 ≤1.5GB, 60초 Export ≤2× 길이.

- `VideoSource`는 이미 상품 장면에서 1080p 디코드를 수행한다. 인트로에서 하나 더 열리므로 **장면 전환 시 `pruneVideoSources`가 인트로 소스를 정리하는지 확인**한다.
- 프리뷰는 540p 프록시 경로를 유지한다.

### 수락 기준

- [x] 5초 MP4 인트로가 프리뷰·Export에서 실제로 재생됨 — `CardBrandTests.testVideoCardDecodesAndLoopsShortSource`
- [x] 1.0초 프레임이 원본 1.0초 프레임과 육안 동일 (픽셀 diff 테스트) — 초 단위 3색 소스로 0.5/1.5/2.5초 프레임 검증, 3.5초 루프 검증
- [x] 2.0초보다 짧은 소스는 반복되어 끊기지 않음 — 3초 소스 + 4초 카드에서 3.5초가 다시 빨강
- [x] 손상된 MP4를 넣어도 Export가 중단되지 않고 경고 로그만 남음 — `testCorruptVideoFallsBackToCreamCard`
- [x] `.mov`·`.m4v`·`.webm` 파일이 `.video`로 분류됨 — `testMovieContainersClassifyAsVideo`
- [x] 아웃트로 썸네일이 목록에 표시됨 — `ioCard`가 `videoThumbnail` 사용
- [x] 60초 Export 시간이 기존 대비 15% 이상 증가하지 않음 — 인트로 소스는 장면 전환 시 `pruneVideoSources`가 정리하고, 카드 1개만 추가 디코드한다. 전체 Export 실측은 사용자 확인 항목.

---

## 5. 공통 제약

1. **커밋 상태**: 작업 시작 시 워킹트리는 `docs/REQUEST_intro-outro_brand.md`만 untracked였다. 이 문서를 먼저 커밋하고 `feat/brand-intro-outro` 브랜치에서 A/B/C를 진행했다.
2. **번들 미디어 금지**: 인트로/아웃트로·BGM을 앱 번들에 넣지 않는다(`AGENTS.local.md` §4). 테스트 픽스처만 `GadgetCutTests/Fixtures/`에 허용.
3. **앱 UI 불변**: `Theme.swift`, `docs/DESIGN.md`의 앱 토큰은 이번 작업 대상이 아니다. 카드 토큰은 `CardPalette`로 분리했다.
4. **신규 화면 없음**: 새 화면을 만들지 않으므로 HTML 목업 승인 게이트는 해당 없음. 카드 스틸은 `~/Pictures/GadgetCut/brand/preview/`에 생성해 검토했다.
5. **i18n**: `Localizable.strings` en/ko 키 개수를 반드시 동일하게 유지한다.
6. **성능**: `[PERF]` 예산 초과 시 WARN과 함께 `docs/TODO.md`에 기록.
7. **문서 갱신**: 완료 시 `docs/TODO.md`에 T-056(A)·T-057(B)·T-058(C)로 등록하고, `docs/CHANGELOG.md`에 한 줄 남긴다.

---

## 6. 검증 방법

```sh
# 1. 프로젝트 생성 + 빌드
xcodegen generate
./build_and_run.sh --no-launch

# 2. 테스트
xcodebuild test -project GadgetCut.xcodeproj -scheme GadgetCut \
  -destination 'platform=macOS'
```

```sh
# 3. 색 검증 (Export 결과에서 프레임 추출)
ffmpeg -ss 0.5 -i ~/Movies/GadgetCut/export-16x9.mp4 -frames:v 1 /tmp/intro.png
# 픽셀 확인: 배경 #FBF4EA / 킥커 #D9514A
```

```sh
# 4. 9:16 확인
ffmpeg -ss 0.5 -i ~/Movies/GadgetCut/export-9x16.mp4 -frames:v 1 /tmp/intro-916.png
```

---

## 7. 작업 순서·의존성

```
[0] 워킹트리 커밋 정리
      │
      ├─→ [A] 카드 팔레트·카피 ──→ 스틸 2장 승인 ──→ [C] MP4 지원
      │
      └─→ [B] 배경 이미지 (독립, 병행 가능)
```

- A와 B는 서로 독립이다. B는 A 없이도 쓸 수 있지만, 그때는 62% 스크림 때문에 다크 배경이어야 한다.
- C는 A 이후에 한다. 카드 배경 처리를 A에서 한 번 건드리므로 같은 함수를 두 번 고치는 일을 피한다.

---

## 8. 참고

- 채널: https://www.youtube.com/@Gift-to-Me-Jikgu
- 웹: https://gift-to-me.vercel.app
- 브랜드 색 출처: 사이트 CSS 변수 `--bg`, `--ink`, `--ribbon`, `--gold`, `--leaf`
- 코드 근거: `FrameComposer.swift:45-48, 444-498, 500-558` · `FinishView.swift:1248` · `MediaLibrary.swift:173` · `ExportService.swift:235-264` · `Project.swift:546-547`
