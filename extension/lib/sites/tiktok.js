/* TikTok：网页上的视频是哪一个，下载按钮放在哪（设计稿 work/native-buttons/design/tiktok.jpg）。
 * 推荐流（/foryou、/following、/explore）：每一格是一个 article（data-e2e=recommend-list-item-container），播放器外层的 id 是 xgwrapper-<序号>-<视频编号>；
 * 网址一直是 /foryou，不跟着换，所以编号只从播放器上取。这一格里没有作者的链接，交给下载引擎的地址写成 tiktok.com/@/video/<编号>（yt-dlp 认，作者可以空着，2026-11-28 实测）。
 * 单个视频页（/@用户名/video/<编号>）用网址。下载引擎读回的 id 就是视频编号。
 * 按钮：视频旁边那一列（点赞、评论、收藏、分享）里分享下面，实心图标 + 「下载」，菜单往左开。 */

const XG = /^xgwrapper-\d+-(\d{6,})$/;

function idOf(v, loc) {
  for (let e = v; e && e !== document.body; e = e.parentElement) {
    const m = (e.id || '').match(XG);
    if (m) return m[1];
  }
  const m = loc.pathname.match(/^\/@([\w.-]*)\/video\/(\d{6,})/);
  return m ? m[2] : '';
}

export function owner(v, loc = location) {
  const id = idOf(v, loc);
  if (!id) return null;
  const pm = loc.pathname.match(/^\/@([\w.-]+)\/video\/(\d+)/);
  const art = v.closest('article');
  const a = art && art.querySelector('a[href^="/@"]');
  const user = pm && pm[2] === id ? pm[1] : a ? (a.getAttribute('href').match(/^\/@([\w.-]+)/) || [])[1] || '' : '';
  return { url: `https://www.tiktok.com/@${user}/video/${id}`, key: id, n: 1, of: 1, el: art, match: x => x == null ? null : String(x) === id };
}

/** 往上找到「那一列里的一项」：它的上一层有好几个看得见的孩子 */
function itemOf(el, min = 3) {
  for (let e = el; e && e.parentElement && e !== document.body; e = e.parentElement) {
    if ([...e.parentElement.children].filter(c => c.getBoundingClientRect().width > 0).length >= min) return e;
  }
  return null;
}

export function slots(doc = document) {
  const out = [];
  for (const share of doc.querySelectorAll('[data-e2e="share-icon"]')) {
    if (!share.getBoundingClientRect().width) continue;
    const item = itemOf(share);
    if (!item) continue;
    // 那一列在这一格里就是这一格的视频；不在（整页只有一列）就是窗口正中那一格的
    const art = item.closest('article') || nearest(doc);
    const v = art && art.querySelector('video');
    if (!v) continue;
    out.push({ bar: item.parentElement, parent: item.parentElement, after: item, videos: [v], ...(horizontal(item.parentElement, item) ? { style: 'row', align: 'left' } : { style: 'col', side: 'left' }), icon: 'fill', ref: item });
  }
  return out;
}
function nearest(doc) {
  let best = null, d = Infinity;
  for (const a of doc.querySelectorAll('article')) {
    const r = a.getBoundingClientRect();
    const dd = Math.abs(r.top + r.height / 2 - innerHeight / 2);
    if (r.height && dd < d && a.querySelector('video')) { d = dd; best = a; }
  }
  return best;
}
/** 那一排是横的还是竖的：分享那一项旁边有没有和它在同一行的兄弟（有就是横的） */
function horizontal(bar, item) {
  const r = item.getBoundingClientRect();
  return [...bar.children].some(c => {
    if (c === item || c.localName === 'captae-nb') return false;
    const q = c.getBoundingClientRect();
    return q.width > 0 && Math.abs(q.left - r.left) > r.width / 2 && Math.abs(q.top + q.height / 2 - (r.top + r.height / 2)) < r.height / 2;
  });
}
export const CSS = ``;
