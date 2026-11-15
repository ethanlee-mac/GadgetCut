# docs/mockups — HTML 목업

규칙: `rules/design/mockup.md` (HTML 단일 파일, L2, 승인 후 구현)

## Editor (P0.5)
| 플로우 | 파일 | 상태 | 비고 |
|---|---|---|---|
| 목록 | `editor/index.html` | approved | 흐름 카드 · 상태 링크 · P0 반영 · 토큰 |
| 수집 | `editor/01-import.html` | approved | Pick JSON v2 검사, 4×16:9 미디어 |
| 구성 | `editor/02-compose.html` | approved | 장면 7 + 대본 7, state-aware chrome |
| 다듬기 | `editor/03-finish.html` | approved | 자막 위치·여백·프리셋, Export 5시트 |

- 뷰포트: macOS 1280×800 (`editor/_shot.html` iframe로 결정적 캡처)
- 언어: `?lang=ko|en`, 테마: dark 고정
- 상태: `?state=default|empty|loading|error`
- Export 시트: `?sheet=none|ready|rendering|complete|error`
- 비율: `?ratio=169|916` · 목업 크롬 숨김: `?bar=0`
- 스크린샷 22장: `editor/shots/` (1280×800, **로컬 리뷰 전용 · gitignore**)
- 승인 태그: `design-editor-v1`
- 토큰 인라인: 2026-11-15 `tokens.css`를 4개 파일의 `<style>`에 복사했다(외부 CSS 0, 인라인 전후 렌더 픽셀 동일).

## Features (P3 확장 화면, 2026-11-15)

| 플로우 | 파일 | 상태 | 비고 |
|---|---|---|---|
| 목록 | `features/index.html` | approved | T-043/047/048/049 요약 |
| 링크 가져오기 | `features/01-url-import.html` | approved | URL → JSON-LD/Open Graph 추출, 4상태 |
| 무료 음원 | `features/02-music-catalog.html` | approved | Openverse 검색 · 미리듣기 · BGM 사용 |
| 배치 내보내기 | `features/03-batch-export.html` | approved | 큐 · 진행 · 실패 격리 |
| 번역·더빙 | `features/04-compose-translate.html` | approved | 구성 화면 대본 카드 아래 막대 |

- 토큰은 `editor/tokens.css` 기준을 그대로 **각 파일에 인라인**한다(외부 CSS 의존 0 → 어디서 열어도 그대로 보인다).
- 언어 `?lang=ko|en`, 상태 `?state=…`(화면별 다름).
- 2026-11-15 사용자 승인. 이후 배치 내보내기 창은 전역 내보내기 큐로 통합됐다(아래 Library 참고).

## Library (다중 프로젝트, 2026-11-15)

| 플로우 | 파일 | 상태 | 비고 |
|---|---|---|---|
| 목록 | `library/index.html` | approved | 라이브러리 → 문서 창 → 내보내기 큐 요약 |
| 라이브러리 | `library/01-library.html` | approved | 카드·검색·이름 변경·휴지통, 시작 화면 |
| 내보내기 큐 | `library/02-export-queue.html` | approved | 전역 1창, 직렬 렌더, 실패 격리 |
| 문서 창 가져오기 | `library/03-document-import.html` | approved | 최근·샘플 제거, 소스 3경로만 |

- 토큰은 features와 같이 각 파일에 인라인한다(외부 CSS 의존 0).
- 2026-11-15 사용자 승인. 태그: `design-library-v1`.
- 라이브러리 기본 위치: `~/Documents/GadgetCut` (설정에서 변경).
- 문서 창은 프로젝트마다 하나, 자동 저장도 프로젝트별.

## 검토 포인트

1. **01 수집** — 원문 JSON 읽기 전용, v1 파일 오류 차단, 미디어 9개 선택 상태.
2. **02 구성** — 한 문장 = 한 장면, 순서/미디어/길이만 편집. empty/loading/error에서 장면 수·푸터를 숨겨 stale 데이터가 보이지 않게 함.
3. **03 다듬기** — 자막 블록 드래그 위치, 테두리 여백 0–12px, 16:9/9:16 별도 저장. 인스펙터는 미리보기·위치·여백·잉크 규칙만, 전역 스타일(크기/외곽선/그림자/폭/줄간격)은 하단 패널이 담당.
4. **Export** — 2개(16:9/9:16) 동시 렌더, 진행률·단계·디스크 오류·이어서 렌더.

## 캡처

```bash
# 로컬 서버 (자동 캡처용으로만)
cd docs/mockups/editor && python3 -m http.server 8765 --bind 127.0.0.1

# 1280×800 iframe → 1400×1000 창 → 상단 크롭
chrome --headless=new --window-size=1400,1000 --screenshot=/tmp/raw.png \
  "http://127.0.0.1:8765/_shot.html?page=03-finish.html&lang=ko&state=default&sheet=none&ratio=169&bar=0"
ffmpeg -i /tmp/raw.png -vf crop=1280:800:0:0 shots/03-finish-default-169-ko.png
```

직접 `--window-size=1280,800`은 `innerHeight`가 713/734로 흔들려 최종 캡처에 쓰지 않는다.
