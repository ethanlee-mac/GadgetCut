# Pick JSON 가져오기

GadgetCut의 시작점은 **Pick JSON v2** 한 개입니다. 두 가지 방법이 있습니다.

| 방법 | 버튼 | 준비물 |
| --- | --- | --- |
| 링크에서 가져오기 (쉬움) | 수집 화면 좌측 하단 `링크에서 가져오기` | 상품 페이지 URL |
| JSON 파일 열기 | 좌측 하단 `JSON 열기` 또는 파일 끌어다 놓기 | `.json` 파일 1개 |
| 라운드업 | `라운드업` 버튼 | JSON 2~10개(파일명 순위) |

## 1. 링크에서 가져오기

1. `링크에서 가져오기` → 상품 URL 입력 → `페이지 열기`
2. 앱이 JSON-LD `Product` → Open Graph → 페이지 텍스트 순서로 제목·가격·브랜드·이미지를 추출합니다.
3. 값이 맞으면 `프로젝트로 가져오기`.

로그인·차단이 필요한 페이지는 실패할 수 있습니다. 그때는 JSON 파일을 사용하세요.

## 2. JSON 파일

### 최소 형태

```json
{
  "v": 2,
  "originalUrl": "https://shop.example.com/products/thing",
  "title": "상품 이름",
  "images": ["https://cdn.example.com/thing-1.jpg"],
  "videos": []
}
```

가져오기 검증 규칙(`PickImportService.validate`):

- `v`는 **2**여야 합니다. 문자열 `"2"`도 허용됩니다.
- `title`이 비어 있으면 차단됩니다.
- `images + videos`가 **1개 이상**이어야 합니다. 없으면 차단됩니다.
- `description`이 비면 경고만 표시되고, 대본은 `features` 위주로 만들어집니다.
- `features`가 비면 제목·설명만으로 대본을 만듭니다.
- `aiSummary`가 비면 경고 없이 기존 `features`·`description` 경로로 폴백합니다. 문장을 그대로 읽지 않고, 숫자+단위가 있는 사실만 장면 비트로 씁니다.

### 전체 필드

| 필드 | 형식 | 설명 |
| --- | --- | --- |
| `v` | Int/String | 필수. `2` |
| `originalUrl` | String | 상품 원본 링크. `affiliateUrl`이 없을 때 Export 설명의 구매 링크로 사용 |
| `url` | String | 구버전 폴백. `originalUrl`·`affiliateUrl`이 모두 없을 때만 사용 |
| `affiliateUrl` | String | 선택. 있으면 Export 설명의 구매 링크로 **우선 사용**하고 제휴 문구를 덧붙임 |
| `aiSummary` | [String] 또는 String | 선택. 마켓의 AI 요약. 숫자·단위가 있는 사실 불릿만 대본 재료로 사용(마케팅 문구·가격·프로모션 제외). `ai_summary`·`summary` 키도 허용 |
| `marketplace` | String | 판매처 이름. 없으면 `PICK` |
| `title` | String | 필수 |
| `brand` | String | 브랜드 |
| `priceText` | String | 표시용 가격 문자열(`₩89,000`). 구버전 `price`도 허용 |
| `currency` | String | `KRW`, `USD` 등 |
| `rating` | String | `"4.6"` |
| `description` | String | 상품 설명. 대본 재료 |
| `features` | [String] | 특징 목록. 대본 재료 |
| `images` | [String] | **http(s) 직접 링크만**. 로컬 경로 불가 |
| `videos` | [String] | **http(s) 직접 링크만**. `.mp4`/`.mov` 권장 |
| `hasVideoTag` | Bool | 선택. 수집 화면 표시용 |

### 미디어 링크 규칙

- `images`/`videos`는 `URLSession`으로 내려받으므로 **http(s) URL만** 동작합니다. `/Users/...` 같은 로컬 경로는 가져오지 못합니다.
- 리다이렉트는 따라갑니다. 쿼리 토큰이 만료되는 CDN 링크는 나중에 실패할 수 있습니다.
- 400px 미만 이미지는 `저해상도 이미지 자동 제외` 설정이 켜져 있으면 제외됩니다(기본값: 제외 안 함).
- 영상은 `includeProductVideo`가 켜져 있을 때만 구성에 포함됩니다.

## 3. 바로 해 보기

가장 빠른 길: 앱 수집 화면 좌측 하단 **`샘플 JSON으로 시작`** 버튼. `~/Downloads/GadgetCut-sample.json`을 저장하고 바로 엽니다.

파일로 직접 해 보려면 저장소의 샘플을 사용하세요: `docs/samples/pick-sample.json`

```bash
open ~/Applications/GadgetCut.app
# 앱에서 JSON 열기 → 위 파일 선택
```

샘플은 8장 이미지(`picsum.photos`)와 1개 영상(Google 샘플 버킷)을 씁니다. 네트워크가 막히면 제목·설명은 그대로 두고 `images`만 실제 상품 이미지 URL로 바꾸면 됩니다.

## 4. 가져온 뒤 흐름

1. **수집**: 검증 체크(스키마·제목/가격·미디어) 확인 → 미디어 다운로드 → `대본 생성`
   - 갤러리에 없는 컷은 미디어 영역에 **파일을 끌어다 놓거나** `+ 파일 추가`로 넣는다. 파일은 앱 캐시로 복사되고, 같은 파일은 중복 추가되지 않는다. 브라우저 상품 본문의 이미지를 직접 끌어와도 된다.
2. **구성**: 장면별 미디어·자막 수정. 인스펙터 미디어 그리드는 전체 소스를 보여 주며, 선택지는 스크롤로 찾는다. 인트로/아웃트로는 설정 > 출력에서 한 번만 지정
3. **마무리**: BGM·자막 스타일·내보내기 설정
4. **내보내기**: 기본 저장 위치 `~/Movies/GadgetCut/`

## 5. 자주 막히는 곳

| 증상 | 원인 | 해결 |
| --- | --- | --- |
| `v=2` 오류 | `v`가 없거나 1 | `"v": 2` 추가 |
| 제목 오류 | `title` 누락/공백 | 채우기 |
| 미디어 오류 | `images`·`videos` 모두 비어 있음 | URL 1개 이상 |
| 이미지가 안 받아짐 | 로컬 경로이거나 401/403 | 공개 http(s) 링크로 교체 |
| 사진이 4장만 보임 | 구버전(≤0.2.2) | v0.2.3 이상 사용 |
| 대본이 빈약함 | `description`·`features` 없음 | 두 필드 보강 |
