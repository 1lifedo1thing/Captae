/* Instagram：网页上的视频是哪一个帖子，下载按钮放在哪（设计稿 work/native-buttons/design/instagram.jpg）。
 * Reels 页（/reels/<短编号>/）：每一格里没有自己的链接，网址跟着正在播的那一格换，所以只认窗口正中那一格（别的格认不出，按钮也看不到）。
 * 首页信息流、帖子页：帖子（article）里第一个 /p/<短编号>/ 或 /reel/<短编号>/ 的链接（liked_by 这类后缀去掉）；帖子页、单个 Reel 页用网址。
 * 下载引擎读回的 id 是短编号（多张的帖子读回来是列表，列表本身的 id 是短编号）。2026-11-28 实测。
 * 按钮：Reels 右边那一列（赞、评论、转发、分享、收藏、更多）分享下面，线性图标 + 「下载」，菜单往左开；信息流里帖子下面那一排（赞、评论、转发、分享）分享后面。 */

const CODE = /^\/(?:[\w.]+\/)?(p|reel|reels|tv)\/([\w-]{5,})/;
const SHARE = /^(分享|Share|分享到|Compartir|Partager|Teilen|シェア|공유)$/;

function center(v) {
  const r = v.getBoundingClientRect();
  return r.height > 0 && r.top < innerHeight / 2 && r.bottom > innerHeight / 2;
}

export function owner(v, loc = location) {
  const art = v.closest('article');
  if (art) {
    for (const a of art.querySelectorAll('a[href]')) {
      const m = (a.getAttribute('href') || '').match(CODE);
      if (m) return mk(m[2], m[1] === 'p' ? 'p' : 'reel', art);
    }
  }
  const m = loc.pathname.match(CODE);
  // 网址上的编号只给窗口正中正在播的那一个（Reels 往下滑时网址先换、下一格才到正中）
  if (m && center(v)) return mk(m[2], m[1] === 'p' ? 'p' : 'reel', null);
  return null;
}
function mk(code, kind, el) {
  return { url: `https://www.instagram.com/${kind}/${code}/`, key: code, n: 1, of: 1, el, match: x => x == null ? null : String(x) === code };
}

function itemOf(el, min) {
  for (let e = el; e && e.parentElement && e !== document.body; e = e.parentElement) {
    if ([...e.parentElement.children].filter(c => c.getBoundingClientRect().width > 0).length >= min) return e;
  }
  return null;
}

export function slots(doc = document) {
  const out = [];
  for (const svg of doc.querySelectorAll('svg[aria-label]')) {
    if (!SHARE.test((svg.getAttribute('aria-label') || '').trim()) || !svg.getBoundingClientRect().width) continue;
    const art = svg.closest('article');
    if (art) {
      // 信息流：那一排是横的（赞、评论、转发、分享），只给带视频的帖子
      const v = art.querySelector('video');
      const item = itemOf(svg.closest('[role=button], button, a') || svg, 3);
      if (!v || !item) continue;
      out.push({ bar: item.parentElement, parent: item.parentElement, after: item, videos: [v], style: 'row', icon: 'line', ref: item, align: 'left' });
      continue;
    }
    // Reels：竖的一列（赞、评论、转发、分享、收藏、更多）；往上找到包着视频的那一层，找这一列对应的视频
    // 分享那一项：往上第一层有 3 个以上看得见的兄弟（Reels 那一列有 6 项；帖子页那一排左边一组是赞、评论、分享）
    const item = itemOf(svg.closest('[role=button], button, a') || svg, 3);
    if (!item) continue;
    let v = null;
    for (let e = item.parentElement; e && e !== document.body && !v; e = e.parentElement) v = e.querySelector('video');
    if (!v) continue;
    // 帖子页（/reel/<短编号>/，没登录时）上那一排是横的（赞、评论、分享 | 收藏），不是 Reels 那种竖的一列
    const row = horizontal(item.parentElement, item);
    out.push({ bar: item.parentElement, parent: item.parentElement, after: item, videos: [v], style: row ? 'row' : 'col', icon: 'line', ref: item, ...(row ? { align: 'left' } : { side: 'left' }) });
  }
  return out;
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
