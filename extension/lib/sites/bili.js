/* B 站：网页上的视频是哪个视频（哪一 P）。
 * 视频页的播放器：网址里的 BV 号和 p=；首页、搜索页鼠标停在卡片上的预览：卡片上的视频链接。
 * 下载引擎读回的 id：单 P 是 BV 号，分 P 是「BV 号_p2」；多 P 的视频不带 p= 时读回的是列表，各条也是这样编号。
 * 番剧页（/bangumi/play/…）照网址交出去，不比对（编号的写法不一样）。 */

const BV = /\/video\/(BV[0-9A-Za-z]{10}|av\d+)/i;

function forVideo(bv, part, url) {
  const want = part > 1 ? [`${bv}_p${part}`] : [bv, `${bv}_p1`];
  return { url, key: part > 1 ? `${bv}_p${part}` : bv, n: 1, of: 1, match: x => x == null ? null : want.includes(String(x)) };
}

export function owner(v, loc = location) {
  // 卡片上的悬停预览（首页、搜索、视频页右边的推荐）：预览播放器就放在卡片自己的链接 a.bili-video-card__image--link 里面
  const a = v.closest('a[href*="/video/"]') || v.closest('.bili-video-card, .bili-feed-card, .video-card, [class*="video-card"]')?.querySelector('a[href*="/video/"]');
  if (a) {
    const m = (a.getAttribute('href') || '').match(BV);
    return m ? forVideo(m[1], 1, `https://www.bilibili.com/video/${m[1]}`) : null;
  }
  // 视频页、番剧页的播放器（#bilibili-player）；首页的预览也是同一种播放器（.bpx-player-container），所以只认这个 id
  if (v.closest('#bilibili-player, #playerWrap')) {
    if (/^\/bangumi\//.test(loc.pathname)) return { url: loc.href, key: '', n: 1, of: 1, match: () => null };
    const m = loc.pathname.match(BV);
    if (!m) return null;
    return forVideo(m[1], parseInt(new URLSearchParams(loc.search).get('p') || '1', 10) || 1, loc.href);
  }
  return null;
}

/* ---------------- 工具栏里的下载按钮（设计稿 work/native-buttons/design/bilibili.jpg） ----------------
 * 视频页「点赞 投币 收藏 转发」后面，实心图标 + 「下载」。按钮的外壳用 B 站自己的 toolbar-left-item-wrap，间距和旁边几个一样。 */
export function slots(doc = document) {
  const main = doc.querySelector('.video-toolbar-left-main');
  const v = doc.querySelector('#bilibili-player video');
  if (!main || !v) return [];
  const items = [...main.querySelectorAll(':scope > .toolbar-left-item-wrap')].filter(e => e.localName !== 'captae-nb');
  const last = items[items.length - 1];
  if (!last) return [];
  return [{ bar: main, parent: main, after: last, videos: [v], style: 'bili', ref: last.querySelector('.video-toolbar-left-item, div') || last, hostClass: 'toolbar-left-item-wrap', align: 'left' }];
}

/* 和「点赞 投币 收藏 转发」一样：28px 图标 + 13px 字，颜色取旁边那个（--c），悬停 B 站蓝 */
export const CSS = `
:host { display: flex; align-items: center; }
.b.bili { height: 28px; gap: 8px; color: var(--c, #61666d); font-size: 13px; font-weight: 500; line-height: 28px; white-space: nowrap; }
.b.bili .ico, .b.bili .ico svg { width: 28px; height: 28px; }
.b.bili[aria-expanded="true"] { color: #00aeec; }
@media (hover: hover) and (pointer: fine) {
  .b.bili:hover { color: #00aeec; }
}
`;
