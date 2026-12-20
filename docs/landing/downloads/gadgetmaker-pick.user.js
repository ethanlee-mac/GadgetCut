// ==UserScript==
// @name         GadgetMaker Pick (Safari)
// @namespace    gadgetmaker-pick
// @version      0.4.8
// @description  상품페이지에서 버튼 하나로 제목·브랜드·가격·이미지·AI요약을 뽑아 JSON 복사
// @author       you
// @match        *://*.amazon.com/*
// @match        *://*.aliexpress.com/*
// @match        *://*.ebay.com/*
// @run-at       document-idle
// @grant        none
// @license      MIT
// ==/UserScript==

// 크롬 확장 apps/ext (GadgetMaker Pick) 대응 Safari 유저스크립트.
// 계약 v2 동일 + 옵션 추가: {v, url, originalUrl, affiliateUrl, marketplace, title,
// brand, priceText, currency, images[], features[], specifications{}, videos[],
// description, hasVideoTag, rating, error}
// aiSummary는 알리 "AI 상품 요약" 노드가 있을 때만 붙는 string[](없으면 키 생략).
// v2 유지(추가 필드만, 없으면 ""), 맥앱 구버전은 모르는 키를 무시한다.
// specs: specifications = 라벨→값 전체 보존(대본·검색용), features = 정규화·중요도 정렬(대본용).
// 차이점: nativeMessaging(맥앱 전송) 없음 → JSON 복사만 제공.
(function () {
  'use strict';
  if (globalThis.__gmPickLoaded) return;
  globalThis.__gmPickLoaded = true;

  // ---------- 추출 (content/extract.js 이식 + 알리 수정) ----------
  const text = (el) => (el ? el.textContent.trim().replace(/\s+/g, ' ') : '');
  const clean = (s) => String(s || '').trim().replace(/\s+/g, ' ');
  // 중복 판정용 정규화 (쿼리·해시 제거)
  const normKey = (u) => {
    try { return String(u).split('#')[0].split('?')[0]; } catch (e) { return String(u); }
  };
  const first = (sels) => {
    for (const s of sels) {
      try {
        const el = document.querySelector(s);
        if (el) return el;
      } catch (e) { /* next */ }
    }
    return null;
  };
  const allText = (sels, cap) => {
    const out = [];
    for (const s of sels) {
      try {
        document.querySelectorAll(s).forEach((el) => {
          const t = text(el);
          if (t && t.length > 1 && !out.includes(t)) out.push(t);
        });
      } catch (e) { /* next */ }
      if (out.length >= cap) break;
    }
    return out.slice(0, cap);
  };
  const largestSrc = (img) => {
    try {
      const ss = img.getAttribute('srcset');
      if (ss) {
        let best = '', bestW = 0;
        for (const part of ss.split(',')) {
          const seg = part.trim().split(/\s+/);
          const u = seg[0], d = seg[1];
          const w = d && d.endsWith('w') ? parseInt(d, 10) : 0;
          if (u && w > bestW) { best = u; bestW = w; }
        }
        if (best) return best;
      }
      const ds = img.dataset || {};
      return img.currentSrc || img.src || ds.oldHires || ds.src || ds.lazySrc || ds.original || '';
    } catch (e) { return ''; }
  };
  // 잡이미지(아이콘·배지) 제외: 치수 파일명, bare-hash png
  const isJunkImg = (u) => {
    try {
      const base = normKey(u).split('/').pop() || '';
      if (/\d{2,}x\d{2,}\.(png|jpe?g|webp)$/i.test(base)) return true;
      if (/^[A-Za-z0-9]{20,}\.png$/i.test(base)) return true;
    } catch (e) { /* keep */ }
    return false;
  };
  const collectImages = (sels, cap) => {
    const out = [], seen = {};
    const push = (u) => {
      if (typeof u !== 'string' || !u.startsWith('http')) return;
      const k = normKey(u);
      if (!seen[k]) { seen[k] = true; out.push(u); }
    };
    for (const s of sels) {
      try {
        document.querySelectorAll(s).forEach((img) => {
          try {
            const nw = img.naturalWidth || 0, nh = img.naturalHeight || 0;
            if ((nw && nw < 120) || (nh && nh < 120)) return;
          } catch (e) {}
          const u = largestSrc(img);
          if (!isJunkImg(u)) push(u);
        });
      } catch (e) { /* next */ }
      if (out.length >= cap) break;
    }
    return out.slice(0, cap);
  };
  const jsonLd = () => {
    try {
      const blocks = [];
      document.querySelectorAll('script[type="application/ld+json"]').forEach((s) => {
        try {
          const j = JSON.parse(s.textContent);
          (Array.isArray(j) ? j : [j]).forEach((o) => {
            if (!o || typeof o !== 'object') return;
            const graphs = o['@graph'] || [o];
            graphs.forEach((g) => {
              const t = String(g['@type'] || '');
              if (t.toLowerCase().includes('product')) blocks.push(g);
            });
          });
        } catch (e) { /* skip */ }
      });
      return blocks[0] || null;
    } catch (e) { return null; }
  };
  const collectVideos = (cap) => {
    const out = [], seen = {};
    const push = (u) => {
      if (typeof u !== 'string' || !u.startsWith('http')) return;
      if (/\.m3u8(\?|#|$)/i.test(u)) return; // HLS 플레이리스트 제외 (맥앱 다운로드 불가, mp4만)
      const k = normKey(u);
      if (!seen[k]) { seen[k] = true; out.push(u); }
    };
    try {
      document.querySelectorAll('video, source').forEach((v) => {
        push(v.src);
        try { if (v.currentSrc) push(v.currentSrc); } catch (e) { /* next */ }
        const d = v.dataset || {};
        ['src', 'videoUrl', 'video-url', 'url', 'hq', 'dataSrc'].forEach((k) => push(d[k]));
        const p = v.parentElement;
        if (p && p.dataset) ['videoUrl', 'video-url', 'url'].forEach((k) => push(p.dataset[k]));
      });
    } catch (e) { /* next */ }
    try {
      let budget = 300000;
      const re = /https?:\/\/[^\s"'<>()\\]+\.mp4(\?[^\s"'<>()\\]*)?/g;
      document.querySelectorAll('script').forEach((s) => {
        if (out.length >= cap || budget <= 0) return;
        const t = s.textContent || '';
        budget -= t.length;
        if (budget <= 0) return;
        let m;
        while (out.length < cap && (m = re.exec(t))) push(m[0]);
      });
    } catch (e) { /* skip */ }
    return out.slice(0, cap);
  };
  // AI 상품 요약: 가장 구체적인 제목 요소 탐색 → 형제 범위 수집 (없으면 "")
  const collectDescription = () => {
    try {
      const cands = Array.from(document.querySelectorAll('h1,h2,h3,h4,div,span,p,li'))
        .filter((el) => {
          const t = clean(el.textContent);
          return t.length < 60 && /AI\s*상품\s*요약/.test(t);
        });
      if (!cands.length) return '';
      cands.sort((a, b) => clean(a.textContent).length - clean(b.textContent).length);
      const head = cands[0];
      const out = [];
      const take = (t) => {
        t = clean(t);
        if (t.length > 10 && !/면책 조항/.test(t) && !/AI\s*상품\s*요약/.test(t) && !out.includes(t)) out.push(t);
      };
      const sweep = (root) => {
        try {
          if (clean(root.textContent).length > 3000) return;
          root.querySelectorAll('li,p').forEach((el) => take(el.textContent));
          root.querySelectorAll('div,span').forEach((el) => {
            if (el.children.length === 0) take(el.textContent);
          });
          if (root.matches && root.matches('li,p') && out.length === 0) take(root.textContent);
        } catch (e) { /* next */ }
      };
      let node = head;
      for (let level = 0; level < 3 && node && out.length < 6; level++) {
        let sib = node.nextElementSibling;
        let hops = 0;
        while (sib && out.length < 6 && hops < 8) {
          hops++;
          sweep(sib);
          sib = sib.nextElementSibling;
        }
        node = node.parentElement;
      }
      if (out.length) return out.join('\n').slice(0, 2000);
    } catch (e) { /* empty */ }
    return '';
  };
  // AI 상품 요약(알리): 제목 노드의 카드에서 불릿 전체를 수집. 접힌 li(더보기)도
  // textContent로 읽고, li가 5개 이하일 때만 더보기 버튼을 눌러 지연 렌더를 기다린다.
  // 없으면 빈 배열 — 호출부에서 JSON 키 자체를 생략한다.
  const collectAiSummary = async () => {
    try {
      const heads = Array.from(document.querySelectorAll('h1,h2,h3,h4,div,span,p'))
        .filter((el) => {
          const t = clean(el.textContent);
          return t.length < 40 && /AI\s*상품\s*요약|AI[-\s]*generated\s+(?:product\s+)?summary|AI\s*(?:商品)?\s*(?:总结|摘要)/i.test(t);
        });
      if (!heads.length) return [];
      heads.sort((a, b) => clean(a.textContent).length - clean(b.textContent).length);
      const head = heads[0];
      const read = (root) => {
        const out = [];
        root.querySelectorAll('li').forEach((li) => {
          const t = clean(li.textContent).slice(0, 300);
          if (t.length > 10 && !/AI\s*상품\s*요약/.test(t) && !/^면책\s*조항/.test(t) && !out.includes(t)) out.push(t);
        });
        return out;
      };
      for (let level = 0; level < 3; level++) {
        let card = head.parentElement;
        for (let up = 0; up < level && card; up++) card = card.parentElement;
        if (!card) break;
        let out = read(card);
        if (!out.length) continue;
        if (out.length <= 5) {
          const btn = Array.from(card.querySelectorAll('button,[role="button"],a'))
            .find((b) => /^(?:더\s*보기|더보기|see\s*more|view\s*more|展开|voir\s*plus|weiter)$/i.test(clean(b.textContent)));
          if (btn) {
            try { btn.click(); } catch (e) { /* keep */ }
            await new Promise((res) => setTimeout(res, 300));
            out = read(card);
          }
        }
        return out.slice(0, 20);
      }
    } catch (e) { /* empty */ }
    return [];
  };
  // 브랜드: JSON-LD → meta → itemprop → 마켓별 DOM → 스펙표(feat·라벨표) 순. 없으면 "".
  const LABEL_RE = /^(브랜드\s*이름|브랜드명|브랜드|Brand\s*Name|Brand)$/i;
  const cleanBrand = (s) => {
    let t = clean(s).slice(0, 100);
    t = t.replace(/^(Brand(\s*Name)?|브랜드(\s*이름|명)?)\s*[:：]\s*/i, '');
    t = t.replace(/^(브랜드\s*이름|브랜드명|Brand\s*Name)\s+(.+)$/i, '$2');
    t = t.replace(/^Visit the\s+/i, '').replace(/\s+Store$/i, '');
    t = t.replace(/\s*-\s*AliExpress.*$/i, '');
    return clean(t).slice(0, 100);
  };
  const brandFromFeatures = (feats) => {
    for (const f of feats || []) {
      const t = clean(f);
      let m = t.match(/(?:Brand(?:\s*Name)?|브랜드\s*이름|브랜드(?:명)?)\s*[:：]\s*(.+)/i);
      if (m && cleanBrand(m[1])) return cleanBrand(m[1]);
      // 콜론 없는 동봉형 ("브랜드 이름 ZEUSLAP")
      m = t.match(/^(?:브랜드\s*이름|브랜드명|Brand\s*Name)\s+(.+)$/i);
      if (m && cleanBrand(m[1])) return cleanBrand(m[1]);
    }
    return '';
  };
  // 스펙 라벨표: 라벨 셀("브랜드 이름") 다음 칸이 값 (알리 스펙 테이블형).
  const brandFromSpecTable = () => {
    try {
      const els = document.querySelectorAll('td, th, dt, dd, div, span, li');
      for (const el of els) {
        let label = '';
        try { label = clean(el.textContent); } catch (e) { continue; }
        if (!label || label.length > 20 || !LABEL_RE.test(label)) continue;
        // a) 바로 다음 형제
        try {
          const sib = el.nextElementSibling;
          if (sib) {
            const c = cleanBrand(sib.textContent);
            if (c && !LABEL_RE.test(c)) return c;
          }
        } catch (e) { /* next */ }
        // b) 부모 행 안에서 라벨 다음 칸
        try {
          const p = el.parentElement;
          if (p) {
            const kids = Array.from(p.children);
            const i = kids.indexOf(el);
            if (i >= 0 && i + 1 < kids.length) {
              const c = cleanBrand(kids[i + 1].textContent);
              if (c && !LABEL_RE.test(c)) return c;
            }
            // c) 부모 텍스트에서 라벨 제거한 나머지
            const rest = clean(p.textContent).replace(label, '');
            const c2 = cleanBrand(rest);
            if (c2 && !LABEL_RE.test(c2) && c2.length >= 1 && c2.length < 100) {
              // 라벨 외 텍스트가 값 1개일 때만
              if (rest && rest.length < 100) return c2;
            }
          }
        } catch (e) { /* next */ }
      }
    } catch (e) { /* empty */ }
    return '';
  };
  const collectBrand = (mp, ld, feats) => {
    try {
      // 1) JSON-LD brand (문자열 | {name} | 배열)
      if (ld && ld.brand) {
        const b = Array.isArray(ld.brand) ? ld.brand[0] : ld.brand;
        const name = typeof b === 'string' ? b : (b && (b.name || b['@id'])) || '';
        const c = cleanBrand(name);
        if (c) return c;
      }
      // 2) meta
      const meta = document.querySelector('meta[property="og:brand"]')?.content
        || document.querySelector('meta[property="product:brand"]')?.content
        || document.querySelector('meta[name="brand"]')?.content || '';
      if (cleanBrand(meta)) return cleanBrand(meta);
      // 3) itemprop=brand (meta content 우선, 없으면 텍스트)
      try {
        const el = document.querySelector('[itemprop="brand"]');
        if (el) {
          const v = el.tagName === 'META'
            ? (el.content || '')
            : (el.querySelector('[itemprop="name"]')?.textContent || el.textContent || '');
          if (cleanBrand(v)) return cleanBrand(v);
        }
      } catch (e) { /* next */ }
      // 4) 마켓별 DOM
      if (mp === 'amazon') {
        const el = first(['#bylineInfo', '#brand', 'a#bylineInfo', '[data-testid="brand"]',
          '.po-brand .a-span9 span', '#productOverview_feature_div tr.po-brand td span']);
        const c = cleanBrand(text(el));
        if (c && !/^(Amazon|Generic|Unbranded)$/i.test(c)) return c;
      } else if (mp === 'aliexpress') {
        const el = first(['[class*="brand-name" i]', '[data-testid*="brand" i]', '.brand-name',
          '[class*="BrandName"]']);
        const c = cleanBrand(text(el));
        if (c) return c;
      } else {
        // ebay: Item specifics 라벨-값 쌍
        try {
          const labels = document.querySelectorAll('.ux-labels-values__labels');
          for (const lb of labels) {
            if (!LABEL_RE.test(clean(lb.textContent))) continue;
            const box = lb.parentElement;
            const val = box ? box.querySelector('.ux-labels-values__values') : null;
            const c = cleanBrand(text(val) || text(lb.nextElementSibling));
            if (c && !LABEL_RE.test(c)) return c;
          }
        } catch (e) { /* next */ }
      }
      // 5) 스펙표 텍스트에서 Brand:/브랜드: 행
      const fb = brandFromFeatures(feats);
      if (fb) return fb;
      // 6) 스펙 라벨표 (라벨 셀 + 값 셀 분리형: "브랜드 이름 | ZEUSLAP")
      const tb = brandFromSpecTable();
      if (tb) return tb;
    } catch (e) { /* empty */ }
    return '';
  };
  // 알리 이미지 URL → 원본 kf 파일.
  //  kf/S<ID>.jpg_220x220q75.jpg_.avif → kf/S<ID>.jpg
  //  kf/S<ID>/<name>.jpg_80x80.jpg    → kf/S<ID>/<name>.jpg
  //  확장자를 떼면 404이므로 원본 확장자는 반드시 유지한다.
  //  /kf/<ID>/48x48.png 같은 아이콘·배지는 상품 이미지가 아니므로 버린다.
  const ALI_ICON_PATH = /\/kf\/[A-Za-z0-9]{8,}\/(?:48x48|60x60|80x80|100x100|120x120|160x160|200x200|220x220)\.(?:png|jpe?g|webp)$/i;
  const aliImage = (u) => {
    try {
      const raw = String(u || '').trim();
      if (!/^https?:\/\//i.test(raw)) return '';
      const url = new URL(raw);
      const p = url.pathname;
      if (ALI_ICON_PATH.test(p)) return '';
      let m = p.match(/^(\/kf\/[A-Za-z0-9]{8,})\.(jpe?g|png|webp)(?:_|$)/i);
      if (m) return url.origin + m[1] + '.' + m[2].toLowerCase();
      m = p.match(/^(\/kf\/[A-Za-z0-9]{8,})\/([^/]+?)\.(jpe?g|png|webp)(?:_|$)/i);
      if (m && !/^\d+x\d+$/.test(m[2])) return url.origin + m[1] + '/' + m[2] + '.' + m[3].toLowerCase();
      if (/^\/kf\//i.test(p) && /\.(jpe?g|png|webp)$/i.test(p)) return url.origin + p;
    } catch (e) { /* skip */ }
    return '';
  };
  // 같은 상품 이미지 판정 키: kf ID 기준 (사이즈 변형 중복 제거)
  const aliImageKey = (u) => {
    try {
      const m = String(u).match(/\/kf\/([A-Za-z0-9]{8,})(?:\/|\.|$)/);
      if (m) return 'kf:' + m[1];
    } catch (e) { /* next */ }
    return normKey(u);
  };
  // 알리 갤러리 한정 수집: DCData 원본 → 갤러리 DOM → 대표 이미지(og).
  // 헤더·리뷰·추천·설명 속 이미지는 갤러리 셀렉터 밖이므로 수집하지 않는다.
  // 상한은 안전장치일 뿐이며, 모든 이미지는 kf 원본으로 정규화·중복 제거된다.
  const ALI_GALLERY_SELS = [
    '[class*=image-view-v2--wrap] img',
    '[class*=main-image--wrap] img',
    '[class*=slider--item] img',
    '[class*=magnifier--image] img',
  ];
  const collectAliImages = (cap) => {
    const out = [], seen = {};
    const push = (u) => {
      const full = aliImage(u);
      if (!full || !/\/kf\//i.test(full)) return;
      const k = aliImageKey(full);
      if (!seen[k]) { seen[k] = true; out.push(full); }
    };
    // 1) 페이지에 심어진 원본 목록 (가장 신뢰도 높음)
    try {
      const dc = globalThis._d_c_ && globalThis._d_c_.DCData;
      if (dc && Array.isArray(dc.imagePathList)) dc.imagePathList.forEach(push);
    } catch (e) { /* next */ }
    // 2) 갤러리 DOM (썸네일 → 원본 정규화, 아이콘 제외)
    for (const s of ALI_GALLERY_SELS) {
      try {
        document.querySelectorAll(s).forEach((img) => {
          try {
            const nw = img.naturalWidth || 0, nh = img.naturalHeight || 0;
            if ((nw && nw < 120) || (nh && nh < 120)) return;
          } catch (e) { /* keep */ }
          const u = largestSrc(img);
          if (u) push(u);
        });
      } catch (e) { /* next */ }
      if (out.length >= cap) break;
    }
    // 3) 대표 이미지
    try {
      const og = document.querySelector('meta[property="og:image"]')?.content || '';
      if (og) push(og);
    } catch (e) { /* next */ }
    return out.slice(0, cap);
  };
  // 알리 스펙 라벨 별칭: 대본에서 읽기 좋은 짧은 라벨로 통일한다.
  const ALI_LABEL_ALIAS = {
    '브랜드 이름': '브랜드',
    '브랜드명': '브랜드',
    '디스플레이 크기': '화면 크기',
    '스크린 크기': '화면 크기',
    '패널 유형': '패널',
    '재생률': '주사율',
    '리프레시율': '주사율',
    '화면 주사율': '주사율',
    '디스플레이 비율': '화면 비율',
    '인터페이스 유형': '인터페이스',
    '인터페이스 종류': '인터페이스',
    '키보드 표준': '배열',
    '백라이트 유형': '백라이트',
    '핫스왑 스위치': '핫스왑',
    '키캡 소재': '키캡',
    '배터리 포함': '배터리',
    '작풍': '스타일',
  };
  const ALI_YES_TEXT = { '터치': '터치스크린', '배터리': '내장 배터리', '핫스왑': '핫스왑 스위치', '패키지': '패키지 포함' };
  const ALI_NONE = /^(?:none|n\/?a|null|없음|해당\s*없음|미지원|무|-|—|\/)$/i;
  const ALI_NO = /^(?:아니요|아니오|미지원|불가|no|false|0)$/i;
  const ALI_YES = /^(?:예|지원|가능|있음|yes|true|1)$/i;
  // 인증·원산지·화학물질 같은 행은 specifications에는 남기고 features(대본)에서는 뺀다.
  const ALI_SPEC_JUNK = /^(?:KC\s*인증|인증\s*정보|인증서|CE\s*인증서|고농도\s*화학|화학\s*물질|제품\s*상태|원산지|모양|브래킷|품질\s*인증|사업자|통관|HS\s*코드|주의\s*사항)/i;
  // 값 정규화: 단위·기호를 통일하고, 불리언/빈 값은 버리거나 라벨만 남긴다.
  const aliSpecNorm = (title, value) => {
    let t = clean(title).replace(/[:：]\s*$/, '');
    let v = clean(value);
    if (!t || !v || t === v) return null;
    v = v.replace(/\s*의\s*경우$/, '').replace(/^[:\-–—]\s*/, '').trim();
    if (!v || ALI_NONE.test(v)) return null;
    t = (ALI_LABEL_ALIAS[t] || t).slice(0, 40);
    if (ALI_YES.test(v)) {
      const label = ALI_YES_TEXT[t] || t;
      return { title: t, value: v, text: label, bool: true };
    }
    if (ALI_NO.test(v)) return null;
    const hz = v.match(/^([\d.]+)\s*(khz|mhz|hz|헤르츠)/i);
    if (hz) v = hz[1] + (/^m/i.test(hz[2]) ? 'MHz' : /^k/i.test(hz[2]) ? 'kHz' : 'Hz');
    v = v.replace(/(\d)\s*[x*×]\s*(\d)/g, '$1×$2');
    v = v.replace(/cd\/m2\b/gi, 'cd/m²').replace(/cd\/m(?!²|2)/gi, 'cd/m²');
    v = v.replace(/\s*,\s*/g, ', ');
    v = v.replace(/\s*호환$/, '');
    if (t === '화면 크기' && /^[\d.]+$/.test(v)) v += '인치';
    return { title: t, value: v, text: t + ': ' + v, bool: false };
  };
  // 알리 스펙: '더 보기' 1회 클릭으로 펼친 뒤 title/desc 쌍을 구조화한다.
  // 접힌 상태에서도 읽히는 항목은 그대로 쓰고, 펼침 실패 시 접힌 값으로 폴백.
  const aliSpecPairs = () => {
    const out = [];
    try {
      document.querySelectorAll('div[class*=specification--prop]').forEach((row) => {
        const t = clean((row.querySelector('div[class*=specification--title]') || {}).textContent);
        const v = clean((row.querySelector('div[class*=specification--desc]') || {}).textContent);
        const p = aliSpecNorm(t, v);
        if (!p) return;
        if (out.some((x) => x.title === p.title && x.value === p.value)) return;
        out.push(p);
      });
    } catch (e) { /* skip */ }
    return out;
  };
  const collectAliFeatures = async () => {
    let pairs = aliSpecPairs();
    try {
      const wrap = document.querySelector('[class*=specification--wrap]');
      const btn = wrap ? Array.from(wrap.querySelectorAll('button,div,span,a'))
        .find((el) => el.children.length === 0 && /^더\s*보기$/.test(clean(el.textContent))) : null;
      if (wrap && btn && !wrap.getAttribute('data-gmp-expanded')) {
        wrap.setAttribute('data-gmp-expanded', '1');
        btn.click();
        let prev = -1;
        for (let i = 0; i < 8; i++) {
          await new Promise((res) => setTimeout(res, 150));
          const n = aliSpecPairs().length;
          if (n > 0 && n === prev) break;
          prev = n;
        }
        pairs = aliSpecPairs();
      }
    } catch (e) { /* keep */ }
    const fallback = pairs.length ? [] : allText(['[class*=specification--wrap] li', '.product-specs li'], 20);
    return { pairs, fallback };
  };
  // 대본 3줄은 features 앞에서부터 읽힌다. 화면/성능 → 키보드 → 연결/전원 →
  // 오디오 → 소재/기타 순으로 안정 정렬하고, 그룹 안에서도 읽기 좋은 순서를 준다.
  const ALI_SPEC_GROUPS = [
    [/^화면 크기$/, /^해상도$/, /^패널$/, /^화면 유형$/, /^주사율$/, /^밝기$/,
      /^화면 비율$/, /^화면 표면$/, /^터치/, /^HDR$/, /^명암비$/, /^응답\s*속도$/,
      /^색\s*재현율$/, /^(?:수직|가로)\s*시야각$/],
    [/^작동 방식$/, /^배열$/, /^키캡$/, /^스위치$/, /^핫스왑$/, /^백라이트$/,
      /^키\s*수$/, /^언어$/, /^레이아웃$/, /^스타일$/],
    [/^인터페이스$/, /^연결$/, /^포트$/, /^무선$/, /^블루투스$/, /^수신기$/,
      /^배터리$/, /^내장 배터리$/, /^충전$/, /^전원$/, /^케이블$/],
    [/^내장 스피커$/, /^스피커$/, /^오디오$/, /^마이크$/, /^카메라$/, /^서브우퍼$/],
    [/^소재$/, /^재질$/, /^크기$/, /^무게$/, /^두께$/, /^색상$/, /^호환$/, /^기능$/,
      /^용도$/, /^유형$/, /^모델$/, /^제조사$/],
  ];
  const aliSpecRank = (title) => {
    if (ALI_SPEC_JUNK.test(title)) return 9;
    if (/^브랜드$/i.test(title)) return 8;
    for (let g = 0; g < ALI_SPEC_GROUPS.length; g++) {
      const idx = ALI_SPEC_GROUPS[g].findIndex((re) => re.test(title));
      if (idx >= 0) return g + idx / 100;
    }
    return 5;
  };
  const sortAliSpecs = (pairs) => (pairs || [])
    .map((p, i) => ({ p, i }))
    .sort((a, b) => (aliSpecRank(a.p.title) - aliSpecRank(b.p.title)) || (a.i - b.i))
    .map((x) => x.p);
  // 스펙 값을 대본용 명사구로. 모르는 라벨은 값만 쓴다.
  const ALI_PHRASE = {
    '화면 크기': (v) => v,
    '패널': (v) => v + ' 패널',
    '해상도': (v) => v + ' 해상도',
    '주사율': (v) => v + ' 주사율',
    '밝기': (v) => v + ' 밝기',
    '화면 비율': (v) => v + ' 화면비',
    '작동 방식': (v) => v,
    '배열': (v) => v + ' 배열',
    '키캡': (v) => v + ' 키캡',
    '백라이트': (v) => v + ' 백라이트',
    '핫스왑': () => '핫스왑 스위치',
    '인터페이스': (v) => v + ' 인터페이스',
    '배터리': (v) => v + ' 배터리',
    '내장 배터리': () => '내장 배터리',
    '내장 스피커': () => '내장 스피커',
    '스피커': (v) => v + ' 스피커',
    '화면 표면': (v) => v + ' 화면',
    '터치': () => '터치스크린',
    '터치스크린': () => '터치스크린',
    '무게': (v) => v + ' 무게',
  };
  const aliPhrase = (p) => {
    if (p.bool) return ALI_YES_TEXT[p.title] || p.title;
    const fn = ALI_PHRASE[p.title];
    if (fn) return fn(p.value);
    return p.value;
  };
  // 한글 조사: 마지막 글자의 종성 유무로 선택한다.
  const koHasFinal = (s) => {
    const t = String(s || '').trim();
    if (!t) return false;
    const ch = t.charCodeAt(t.length - 1);
    if (ch < 0xac00 || ch > 0xd7a3) return false;
    return (ch - 0xac00) % 28 !== 0;
  };
  const koParticle = (s, withFinal, withoutFinal) => (koHasFinal(s) ? withFinal : withoutFinal);
  const koList = (arr) => {
    const a = (arr || []).filter(Boolean);
    if (a.length <= 1) return a[0] || '';
    const last = a[a.length - 1];
    const prev = a[a.length - 2];
    // "A, B와 C": 조사는 마지막 항목이 아니라 그 앞 항목에 붙는다.
    return a.slice(0, -1).join(', ') + koParticle(prev, '과 ', '와 ') + last;
  };
  // 판매자 설명 본문을 읽을 수 없을 때(알리 설명은 이미지/iframe 안) 스펙으로 3문장 요약.
  // NarrationText는 문단별 첫 문장을 먼저 3줄로 쓰므로, 문단을 3개로 나눠
  // 핵심 스펙 → 연결/부가 → 용도 순으로 대본이 중복 없이 읽히게 한다.
  const ALI_SPEC_REST = /^(?:화면 비율|화면 표면|터치|터치스크린|HDR|색\s*재현율|명암비|응답\s*속도|인터페이스|포트|연결|무선|블루투스|수신기|배터리|내장 배터리|충전|전원|케이블|내장 스피커|스피커|오디오|마이크|배열|유형)$/i;
  const buildAliDescription = (specs) => {
    const usable = (specs || []).filter((p) => !ALI_SPEC_JUNK.test(p.title) && !/^브랜드$/i.test(p.title));
    if (!usable.length) return '';
    const find = (re) => usable.find((p) => re.test(p.title));
    const used = new Set();
    let headline = '';
    let core = [];
    if (find(/^(화면 크기|해상도|패널|주사율)$/)) {
      const size = find(/^화면 크기$/);
      const panel = find(/^패널$/);
      headline = [size && size.value, panel && panel.value + ' 패널'].filter(Boolean).join(' ') + ' 디스플레이';
      core = [find(/^해상도$/), find(/^주사율$/), find(/^밝기$/)].filter(Boolean);
    } else if (find(/^(작동 방식|키캡|배열|핫스왑)$/)) {
      const sw = find(/^작동 방식$/);
      headline = (sw ? sw.value + ' ' : '') + '키보드';
      core = [find(/^키캡$/), find(/^핫스왑$/), find(/^백라이트$/)].filter(Boolean);
    } else {
      headline = '제품';
      core = usable.slice(0, 3);
    }
    core.forEach((p) => used.add(p.title));
    const lines = [];
    if (core.length) {
      const coreText = koList(core.map(aliPhrase));
      lines.push(headline + '에 ' + coreText + koParticle(coreText.slice(-1), '을', '를') + ' 갖췄습니다.');
    }
    const rest = usable.filter((p) => !used.has(p.title) && ALI_SPEC_REST.test(p.title)
      && !/^(?:내장 스피커|스피커|유형)$/.test(p.title));
    if (rest.length) {
      const more = koList(rest.slice(0, 3).map(aliPhrase));
      lines.push('또한 ' + more + koParticle(more.slice(-1), '을', '를') + ' 지원합니다.');
    }
    // 3문장: 유형(무선 연결)·시야각·스피커를 용도와 묶는다. 남는 항목은 생략.
    const mods = [];
    const typ = find(/^유형$/);
    if (typ && /블루투스|무선|wireless|bluetooth/i.test(typ.value)) {
      mods.push(typ.value.replace(/\s*무선\s*$/i, ' 무선') + ' 연결');
    }
    const vAngle = find(/^수직\s*시야각$/);
    const hAngle = find(/^가로\s*시야각$/);
    if (vAngle && hAngle) {
      mods.push((vAngle.value === hAngle.value
        ? '수직·가로 ' + vAngle.value
        : '수직 ' + vAngle.value + ', 가로 ' + hAngle.value) + ' 시야각');
    }
    const spk = find(/^(?:내장 스피커|스피커)$/);
    if (spk) mods.push(aliPhrase(spk));
    const use = find(/^용도$/);
    const useText = use ? use.value : '';
    if (mods.length) {
      const modText = koList(mods.slice(0, 2));
      lines.push(modText + koParticle(modText.slice(-1), '을', '를')
        + (useText ? ' 갖춰 ' + useText + '에 적합합니다.' : ' 갖췄습니다.'));
    } else if (useText) {
      lines.push(useText + '에 적합합니다.');
    }
    return lines.join('\n');
  };
  // 어필리에이트 링크 (권장: 수동 클릭 후 읽기, 없으면 "").
  // 알리: 상단 '링크받기' 모달의 s.click 링크를 DOM에서 읽음.
  // 아마존: 모달에 링크 텍스트가 없어 DOM 읽기 불가 → Tracking ID로 Full Link 조립.
  //   + "Copy affiliate link" 클릭 시 클립보드 후크로 Short Link(amzn.to) 캡처.
  const AFF_RE = /https?:\/\/s\.click\.aliexpress\.com\/e\/[\w-]+/i;
  const AMZN_SHORT_RE = /https?:\/\/(?:www\.)?amzn\.to\/[\w-]+/i;
  const AMZN_TAG_RE = /[?&]tag=([\w-]{3,40}-20)\b/i;
  const TRACK_RE = /^[\w.-]{3,40}-20$/;
  try {
    if (!globalThis.__gmClipHook && navigator.clipboard && navigator.clipboard.writeText) {
      const origWrite = navigator.clipboard.writeText.bind(navigator.clipboard);
      globalThis.__gmLastAff = '';
      navigator.clipboard.writeText = function (t) {
        try {
          const s = String(t || '');
          if (s.length < 500 && /^\s*https?:\/\/\S+\s*$/.test(s) &&
            (AFF_RE.test(s) || AMZN_SHORT_RE.test(s) || AMZN_TAG_RE.test(s))) {
            globalThis.__gmLastAff = s.trim();
          }
        } catch (e) { /* keep */ }
        return origWrite(t);
      };
      globalThis.__gmClipHook = true;
    }
  } catch (e) { /* hook optional */ }
  const collectAliAffiliate = () => {
    try {
      if (globalThis.__gmLastAff && AFF_RE.test(globalThis.__gmLastAff)) {
        return globalThis.__gmLastAff.match(AFF_RE)[0];
      }
      const inputs = document.querySelectorAll('input');
      for (let i = 0; i < inputs.length; i++) {
        const v = inputs[i].value || '';
        if (v && v.indexOf('s.click.aliexpress') !== -1) {
          const m = v.match(AFF_RE);
          if (m) return m[0];
        }
      }
      const areas = document.querySelectorAll('textarea');
      for (let i = 0; i < areas.length; i++) {
        const v = areas[i].value || areas[i].textContent || '';
        if (v && v.indexOf('s.click.aliexpress') !== -1) {
          const m = v.match(AFF_RE);
          if (m) return m[0];
        }
      }
      const anchors = document.querySelectorAll('a[href*="s.click.aliexpress"]');
      for (let i = 0; i < anchors.length; i++) {
        const h = anchors[i].href || '';
        if (AFF_RE.test(h)) return h.match(AFF_RE)[0];
      }
    } catch (e) { /* empty */ }
    return '';
  };
  const collectAmazonTrackingId = () => {
    try {
      // 1) URL ?tag= 파라미터
      let m = String(location.search || '').match(AMZN_TAG_RE);
      if (m) return m[1];
      // 2) SiteStripe 드롭다운 (select/option)
      const opts = document.querySelectorAll('select, option, input');
      for (let i = 0; i < opts.length; i++) {
        const el = opts[i];
        const cands = [el.value, el.textContent];
        try {
          const sel = el.selectedOptions && el.selectedOptions[0];
          if (sel) cands.push(sel.value, sel.textContent);
        } catch (e) { /* next */ }
        for (let j = 0; j < cands.length; j++) {
          const v = String(cands[j] || '').trim();
          if (TRACK_RE.test(v)) return v;
        }
      }
    } catch (e) { /* empty */ }
    return '';
  };
  const collectAmazonAffiliate = (canonical) => {
    try {
      // 1) Copy 캡처 Short Link 우선
      if (globalThis.__gmLastAff &&
        (AMZN_SHORT_RE.test(globalThis.__gmLastAff) || AMZN_TAG_RE.test(globalThis.__gmLastAff))) {
        return globalThis.__gmLastAff.trim();
      }
      // 2) DOM에 노출된 Full/amzn.to 링크
      const html = document.documentElement.innerHTML || '';
      let m = html.match(AMZN_SHORT_RE);
      if (m) return m[0];
      m = html.match(/https?:\/\/(?:www\.)?amazon\.com\/[^\s"'<>]*[?&]tag=[\w.-]{3,40}-20[^\s"'<>]*/i);
      if (m) return m[0];
      // 3) Tracking ID로 Full Link 조립
      const tag = collectAmazonTrackingId();
      if (tag && canonical) {
        const sep = canonical.indexOf('?') === -1 ? '?' : '&';
        return canonical + sep + 'tag=' + tag;
      }
    } catch (e) { /* empty */ }
    return '';
  };
  const marketplace = () => {
    const h = location.hostname;
    if (h.includes('aliexpress')) return 'aliexpress';
    if (h.includes('ebay')) return 'ebay';
    return 'amazon';
  };

  async function extract() {
    const mp = marketplace();
    const ld = jsonLd();
    let canonical = '';
    try { canonical = location.origin + location.pathname; }
    catch (e) { canonical = location.href.split('#')[0].split('?')[0]; }
    if (mp === 'amazon') {
      try {
        const m = String(location.pathname || '').match(/\/(?:dp|gp\/product|gp\/aw\/d)\/([A-Z0-9]{10})/);
        const asin = m ? m[1] : (String(location.pathname || '').match(/\/([A-Z0-9]{10})(?:[/?]|$)/) || [])[1];
        if (asin) canonical = location.origin + '/dp/' + asin;
      } catch (e) { /* keep */ }
    }
    const r = {
      v: 2, url: location.href.split('#')[0], originalUrl: canonical, affiliateUrl: '',
      marketplace: mp,
      title: '', brand: '', priceText: '', currency: '', images: [], features: [],
      specifications: {}, videos: [], description: '', hasVideoTag: false, rating: '', error: '',
    };
    const seenImg = {};
    const pushImg = (u) => {
      if (typeof u !== 'string' || !u.startsWith('http')) return;
      const k = normKey(u);
      if (!seenImg[k]) { seenImg[k] = true; r.images.push(u); }
    };
    try {
      if (ld) {
        if (ld.name) r.title = String(ld.name).slice(0, 200);
        const offers = Array.isArray(ld.offers) ? ld.offers[0] : ld.offers;
        if (offers && offers.price) {
          r.priceText = String(offers.priceCurrency || '') + ' ' + String(offers.price);
          r.currency = String(offers.priceCurrency || '');
        }
        if (ld.image) {
          const imgs = Array.isArray(ld.image) ? ld.image : [ld.image];
          imgs.forEach((u) => {
            const s = typeof u === 'string' ? u : u.url;
            if (s) pushImg(s);
          });
        }
        const agg = ld.aggregateRating;
        if (agg && agg.ratingValue) r.rating = String(agg.ratingValue);
      }
      if (mp === 'amazon') {
        if (!r.title) r.title = text(first(['#productTitle'])).slice(0, 200);
        if (!r.priceText) {
          const p = text(first(['.a-price .a-offscreen', '#corePrice_feature_div .a-offscreen']));
          if (p) r.priceText = p;
        }
        collectImages(['#landingImage', '#altImages img', '#imgTagWrapperId img'], 8).forEach(pushImg);
        r.images = r.images.slice(0, 8);
        r.features = allText(['#feature-bullets li span.a-list-item', '#feature-bullets li'], 8);
      } else if (mp === 'aliexpress') {
        if (!r.title) {
          r.title = (document.querySelector('meta[property="og:title"]')?.content || '').slice(0, 200)
            || text(first(['h1[data-pl]', '.product-title-text'])).slice(0, 200);
        }
        r.title = r.title.replace(/\s*-\s*AliExpress.*$/i, '');
        // 갤러리 한정 이미지: DCData 원본 → 갤러리 썸네일 정규화 → og.
        // LD/og에서 먼저 들어온 썸네일도 원본으로 정규화해 병합한다(전체 페이지 스캔 없음).
        const merged = [], mseen = {};
        const addAli = (u) => {
          const full = aliImage(u);
          if (!full) return;
          const k = aliImageKey(full);
          if (!mseen[k]) { mseen[k] = true; merged.push(full); }
        };
        collectAliImages(40).forEach(addAli);
        r.images.forEach(addAli);
        // 갤러리 밖 이미지는 수집하지 않는다. 40은 안전 상한일 뿐이며 실제로는
        // DCData 원본(보통 6~10장) + 갤러리 썸네일 정규화 결과가 전부다.
        r.images = merged.slice(0, 40);
        // 스펙 전체 펼침 → 구조화 쌍 + 누락 없는 specifications + 대본용 features.
        const spec = await collectAliFeatures();
        const specs = sortAliSpecs(spec.pairs);
        r.specifications = {};
        specs.forEach((p) => { r.specifications[p.title] = p.value; });
        // features는 대본/패널용이므로 인증·유통 잡항목은 빼고, specifications에는 전부 남긴다.
        const feat = specs.filter((p) => !ALI_SPEC_JUNK.test(p.title));
        r.features = feat.length
          ? feat.map((p) => p.text)
          : (spec.fallback.length ? spec.fallback : allText(['[class*=specification--wrap] li', '.product-specs li'], 20));
        r.description = buildAliDescription(specs);
        const aiSummary = await collectAiSummary();
        if (aiSummary.length) r.aiSummary = aiSummary;
        // 가격: 표시가(₩357,959) 우선 → og:price → JSON-LD. 프로모션 꼬리 제거.
        let priceTxt = clean(text(
          document.querySelector('[class*=price-kr--current]')
          || document.querySelector('[class*=price--current]')
          || first(['.product-price-value', '.price-default'])
        ));
        if (!priceTxt) priceTxt = clean(document.querySelector('meta[property="og:price:amount"]')?.content || '');
        if (!priceTxt) priceTxt = clean(r.priceText).replace(/\.$/, '');
        const pm = String(priceTxt).match(/(?:₩|US\s*\$|CA\s*\$|AU\s*\$|HK\s*\$|S\s*\$|NT\s*\$|\$|€|£|¥)\s*[\d.,]+/);
        r.priceText = pm ? pm[0].replace(/\s+/g, ' ') : priceTxt;
        if (!r.currency) {
          if (/₩/.test(r.priceText)) r.currency = 'KRW';
          else if (/€/.test(r.priceText)) r.currency = 'EUR';
          else if (/£/.test(r.priceText)) r.currency = 'GBP';
          else if (/¥/.test(r.priceText)) r.currency = 'JPY';
          else if (/\$/.test(r.priceText)) r.currency = 'USD';
        }
      } else {
        if (!r.title) r.title = text(first(['h1.x-item-title__mainTitle', '#vi-lkhdr-itmTitl'])).slice(0, 200);
        if (!r.priceText) r.priceText = text(first(['.x-price-primary', '#prcIsum', '#mm-saleDscPrc']));
        collectImages(['#icImg', '.ux-image-filmstrip img', '.x-item-image img'], 8).forEach(pushImg);
        r.images = r.images.slice(0, 8);
        // Item specifics(dt 라벨 + dd 값) "라벨: 값" 우선 — 덩어리 컨테이너보다 정확
        var specFeats = [];
        try {
          document.querySelectorAll('dt.ux-labels-values__labels').forEach((lb) => {
            if (specFeats.length >= 8) return;
            const box = lb.parentElement;
            const val = box ? box.querySelector('dd.ux-labels-values__values') : null;
            const t = clean(text(lb)), v = clean(text(val));
            if (t && v) {
              const s = (t + ': ' + v).slice(0, 120);
              if (!specFeats.includes(s)) specFeats.push(s);
            }
          });
        } catch (e) { /* keep */ }
        r.features = specFeats.length
          ? specFeats
          : allText(['.ux-layout-section-evo__item', '.itemAttr'], 8);
      }
      try { r.hasVideoTag = !!document.querySelector('video'); } catch (e) { r.hasVideoTag = false; }
      collectVideos(3).forEach((u) => { if (!r.videos.includes(u)) r.videos.push(u); });
      if (!r.description) r.description = collectDescription();
      if (!r.brand) r.brand = collectBrand(mp, ld, r.features);
      if (mp === 'aliexpress') r.affiliateUrl = collectAliAffiliate();
      else if (mp === 'amazon') r.affiliateUrl = collectAmazonAffiliate(canonical);
      if (!r.title) r.error = '제목 추출 실패 (셀렉터 교체 필요)';
    } catch (e) {
      r.error = '추출 예외: ' + String((e && e.message) || e).slice(0, 120);
    }
    // url은 추적 파라미터가 섞인 주소라 신뢰하지 않는다 — 계약상 정본은 originalUrl.
    r.url = r.originalUrl || r.url;
    return r;
  }

  // ---------- 플로팅 UI ----------
  const CSS_BTN = 'position:fixed;right:20px;bottom:24px;z-index:999999;' +
    'background:#111;color:#fff;border:1px solid rgba(255,255,255,0.35);border-radius:999px;' +
    'padding:10px 16px;font-size:14px;font-weight:700;cursor:pointer;opacity:0.92;' +
    'font-family:-apple-system,sans-serif;';
  const CSS_PANEL = 'position:fixed;right:20px;bottom:76px;z-index:999999;width:480px;max-width:calc(100vw - 40px);max-height:88vh;overflow-y:auto;' +
    'background:#1c1c1e;color:#fff;border:1px solid rgba(255,255,255,0.2);border-radius:12px;' +
    'padding:14px;font-family:-apple-system,sans-serif;font-size:13px;box-shadow:0 8px 30px rgba(0,0,0,0.5);';
  const CSS_ACT = 'background:#0a84ff;color:#fff;border:none;border-radius:8px;' +
    'padding:8px 12px;font-size:13px;font-weight:700;cursor:pointer;margin-right:8px;';
  const CSS_GHOST = 'background:transparent;color:#fff;border:1px solid rgba(255,255,255,0.35);' +
    'border-radius:8px;padding:8px 12px;font-size:13px;cursor:pointer;';

  function msg(t, ok) {
    const m = document.getElementById('gmp-msg');
    if (!m) return;
    m.textContent = t;
    m.style.color = ok === true ? '#30d158' : ok === false ? '#ff453a' : '#aaa';
  }
  function copyPayload(p) {
    const s = JSON.stringify(p);
    const done = () => msg('JSON 복사됨 — 맥앱에 붙여넣기', true);
    const fail = () => {
      try {
        const ta = document.createElement('textarea');
        ta.value = s;
        ta.style.cssText = 'position:fixed;opacity:0;';
        document.body.appendChild(ta);
        ta.select();
        if (document.execCommand('copy')) { done(); }
        else msg('복사 실패', false);
        ta.remove();
      } catch (e) { msg('복사 실패', false); }
    };
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(s).then(done).catch(fail);
      } else fail();
    } catch (e) { fail(); }
  }
  function showPanel(p) {
    closePanel();
    const d = document.createElement('div');
    d.id = 'gmp-panel';
    d.style.cssText = CSS_PANEL;
    const imgs = (p.images || []).slice(0, 24);
    const feats = (p.features || []).slice(0, 20);
    const vids = (p.videos || []).slice(0, 3);
    const desc = p.description || '';
    let h = '';
    h += '<div style="display:flex;align-items:center;gap:8px;margin-bottom:8px;">' +
      '<span style="background:#0a84ff;border-radius:6px;padding:2px 8px;font-size:12px;font-weight:800;">Pick</span>' +
      '<span style="color:#aaa;font-size:12px;">' + escapeHtml(p.marketplace || '') +
      (p.rating ? ' · ★' + escapeHtml(p.rating) : '') + '</span>' +
      '<span style="flex:1;"></span>' +
      '<button id="gmp-close" style="' + CSS_GHOST + 'padding:4px 10px;">✕</button></div>';
    h += '<div style="font-weight:800;font-size:14px;margin-bottom:4px;">' + escapeHtml(p.title || '(제목 없음)') + '</div>';
    if (p.brand) h += '<div style="font-size:12px;color:#aaa;margin-bottom:4px;">브랜드: ' + escapeHtml(p.brand) + '</div>';
    h += '<div style="font-size:18px;font-weight:800;color:#ffd60a;margin-bottom:8px;">' + escapeHtml(p.priceText || '가격 없음') + '</div>';
    if (p.affiliateUrl) h += '<div style="font-size:12px;color:#30d158;margin-bottom:8px;word-break:break-all;">어필: ' + escapeHtml(p.affiliateUrl) + '</div>';
    else if (p.marketplace === 'aliexpress') h += '<div style="font-size:12px;color:#666;margin-bottom:8px;">어필 없음 — 상단 링크받기 클릭 후 다시 Pick, 또는 아래 수동 입력</div>';
    else if (p.marketplace === 'amazon') h += '<div style="font-size:12px;color:#666;margin-bottom:8px;">어필 없음 — Tracking ID 확인 후 다시 Pick, 또는 아래 수동 입력 (Short는 Copy 클릭 후 Pick)</div>';
    else h += '<div style="font-size:12px;color:#666;margin-bottom:8px;">어필 없음 — 아래에 EPN 링크 수동 입력</div>';
    h += '<div style="font-size:12px;color:#aaa;margin-bottom:4px;">어필 링크 (자동/수동)</div>' +
      '<input id="gmp-aff" value="' + String(p.affiliateUrl || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;') + '" placeholder="s.click / amzn.to / ?tag= / EPN 붙여넣기" spellcheck="false" style="width:100%;box-sizing:border-box;background:rgba(255,255,255,0.08);border:1px solid rgba(255,255,255,0.25);border-radius:8px;color:#fff;padding:8px;margin-bottom:8px;font-size:12px;" />' +
      '<div style="font-size:12px;color:#aaa;margin-bottom:4px;">원본 링크</div>' +
      '<input id="gmp-orig" value="' + String(p.originalUrl || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;') + '" placeholder="원본 상품 URL" spellcheck="false" style="width:100%;box-sizing:border-box;background:rgba(255,255,255,0.08);border:1px solid rgba(255,255,255,0.25);border-radius:8px;color:#fff;padding:8px;margin-bottom:8px;font-size:12px;" />';
    if (imgs[0]) {
      h += '<div style="display:flex;gap:8px;margin-bottom:8px;align-items:flex-start;">' +
        (imgs.length > 1
          ? '<div style="display:flex;flex-direction:column;gap:6px;max-height:320px;overflow-y:auto;flex:0 0 auto;">' +
            imgs.map((u, i) => '<img data-gmp-i="' + i + '" src="' + u.replace(/"/g, '') + '" style="width:56px;height:56px;object-fit:cover;border-radius:8px;cursor:pointer;border:' + (i === 0 ? '2px solid #0a84ff;' : '1px solid rgba(255,255,255,0.25);') + '" />').join('') + '</div>'
          : '') +
        '<div style="flex:1;min-width:0;display:flex;align-items:center;justify-content:center;max-height:320px;overflow:hidden;">' +
        '<img id="gmp-main" src="' + imgs[0].replace(/"/g, '') + '" style="max-width:100%;max-height:320px;object-fit:contain;border-radius:8px;display:block;" /></div></div>';
    }
    if (feats.length) {
      h += '<ul style="margin:0 0 8px;padding-left:18px;color:#ddd;">' +
        feats.map((f) => '<li>' + escapeHtml(f) + '</li>').join('') + '</ul>';
    }
    if (vids.length) {
      h += '<div style="margin-bottom:8px;color:#aaa;font-size:12px;">영상 ' + vids.length + '개: ' +
        vids.map((u, i) => '<a href="' + u.replace(/"/g, '') + '" target="_blank" style="color:#0a84ff;">#' + (i + 1) + '</a>').join(' ') + '</div>';
    }
    const ai = (p.aiSummary || []).slice(0, 20);
    if (ai.length) {
      h += '<div style="background:rgba(48,209,88,0.10);border:1px solid rgba(48,209,88,0.35);border-radius:8px;padding:8px 10px;margin-bottom:10px;max-height:220px;overflow-y:auto;">' +
        '<div style="color:#30d158;font-size:12px;font-weight:800;margin-bottom:4px;">AI 상품 요약 · ' + ai.length + '개</div>' +
        '<ul style="margin:0;padding-left:18px;font-size:13px;line-height:1.45;color:#ddd;">' +
        ai.map((t) => '<li>' + escapeHtml(t) + '</li>').join('') + '</ul></div>';
    }
    h += '<div style="background:rgba(255,255,255,0.06);border-radius:8px;padding:10px;margin-bottom:10px;max-height:240px;overflow-y:auto;font-size:13px;line-height:1.5;color:#ddd;white-space:pre-wrap;">' +
      (desc ? escapeHtml(desc) : '<span style="color:#666;">스펙 요약 없음</span>') + '</div>';
    h += '<button id="gmp-copy" style="' + CSS_ACT + 'width:100%;">JSON 복사</button>' +
      '<div id="gmp-msg" style="margin-top:8px;min-height:18px;font-size:12px;"></div>';
    if (p.error) h += '<div style="color:#ff453a;font-size:12px;">' + escapeHtml(p.error) + '</div>';
    d.innerHTML = h;
    document.documentElement.appendChild(d);
    document.getElementById('gmp-close').addEventListener('click', closePanel);
    document.getElementById('gmp-copy').addEventListener('click', () => {
      try {
        const aff = document.getElementById('gmp-aff');
        const orig = document.getElementById('gmp-orig');
        if (aff) p.affiliateUrl = (aff.value || '').trim();
        if (orig) p.originalUrl = (orig.value || '').trim();
      } catch (e) { /* keep auto */ }
      copyPayload(p);
    });
    d.querySelectorAll('[data-gmp-i]').forEach((th) => {
      th.addEventListener('click', () => {
        const m = document.getElementById('gmp-main');
        if (m) m.src = imgs[Number(th.getAttribute('data-gmp-i'))];
        d.querySelectorAll('[data-gmp-i]').forEach((o) => { o.style.border = '1px solid rgba(255,255,255,0.25)'; });
        th.style.border = '2px solid #0a84ff';
      });
    });
  }
  function closePanel() {
    const d = document.getElementById('gmp-panel');
    if (d && d.parentNode) d.parentNode.removeChild(d);
  }
  function escapeHtml(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  }
  function ensureButton() {
    if (document.getElementById('gmp-pick-btn')) return;
    // 상품 페이지만 — 목록에선 숨김. 아마존은 slug형(`/이름/dp/ASIN`) 포함.
    const p = location.pathname || '';
    const mp = marketplace();
    const isProduct = mp === 'amazon'
      ? /\/dp\//.test(p) || /\/gp\/(product|aw\/d)\//.test(p)
      : (/^\/(item|product|dp|itm)\//.test(p) || /item|product|itm/.test(p));
    if (!isProduct) {
      // 상품 페이지만 — 목록에선 숨김 (URL에 item/product/itm/dp 포함 시 표시)
      return;
    }
    const b = document.createElement('button');
    b.id = 'gmp-pick-btn';
    b.textContent = '◆ Pick';
    b.title = 'GadgetMaker Pick — 상품 정보 추출';
    b.style.cssText = CSS_BTN;
    b.addEventListener('click', async (ev) => {
      ev.stopPropagation();
      if (document.getElementById('gmp-panel')) { closePanel(); return; }
      try {
        const p = await extract();
        showPanel(p);
      } catch (e) {
        showPanel({ title: '', marketplace: marketplace(), priceText: '', images: [], videos: [], error: '추출 예외' });
      }
    });
    document.documentElement.appendChild(b);
  }

  setInterval(ensureButton, 2000);
  setTimeout(ensureButton, 1500);
})();
