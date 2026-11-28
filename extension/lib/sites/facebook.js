/* Facebook：网页上的视频是哪一个，下载按钮放在哪。
 * Reels（/reel/<编号>）：网址跟着正在播的那一个换，只认窗口正中那一个；/watch/?v=<编号>、/<主页>/videos/<编号> 用网址；
 * 信息流里的视频帖子：帖子（aria-posinset 那一层，或 role=article）里 /reel/、/videos/、watch?v= 的链接。下载引擎读回的 id 就是视频编号（2026-11-28 实测 /reel/）。
 * 按钮：Reels 右边那一列（赞、评论、分享、更多）分享下面，线性图标 + 「下载」，菜单往左开。信息流里的帖子先用浮在视频上的按钮组（只认对了帖子）。 */

// 分享按钮的名字是「分享」或「分享，173次分享」；「分享对象： 公开」（作者那一行的公开范围）不是
const SHARE = /^(分享|Share|Compartir|Partager|Teilen|シェア|공유)\s*([，,、:：]\s*[\d.,\s]+.*)?$/;

function idOfUrl(href) {
  try {
    const u = new URL(href, location.href);
    if (!/(^|\.)facebook\.com$/.test(u.hostname)) return '';
    return (u.pathname.match(/\/(?:reel|videos)\/(\d{6,})/) || [])[1] || (u.pathname.startsWith('/watch') ? (u.searchParams.get('v') || '').match(/^\d{6,}$/)?.[0] || '' : '');
  } catch { return ''; }
}
function center(v) {
  const r = v.getBoundingClientRect();
  return r.height > 0 && r.top < innerHeight / 2 && r.bottom > innerHeight / 2;
}

export function owner(v, loc = location) {
  const post = v.closest('[aria-posinset], [role=article]');
  if (post) {
    for (const a of post.querySelectorAll('a[href]')) {
      const id = idOfUrl(a.getAttribute('href'));
      if (id) return mk(id, post);
    }
  }
  const id = idOfUrl(loc.href);
  if (id && center(v)) return mk(id, null);
  return null;
}
function mk(id, el) {
  return { url: `https://www.facebook.com/reel/${id}`, key: id, n: 1, of: 1, el, match: x => x == null ? null : String(x) === id };
}

function itemOf(el, min) {
  for (let e = el; e && e.parentElement && e !== document.body; e = e.parentElement) {
    if ([...e.parentElement.children].filter(c => c.getBoundingClientRect().width > 0).length >= min) return e;
  }
  return null;
}

export function slots(doc = document) {
  if (!/^\/reel\//.test(location.pathname)) return [];
  const out = [];
  for (const b of doc.querySelectorAll('[role=button][aria-label]')) {
    if (!SHARE.test((b.getAttribute('aria-label') || '').trim()) || !b.getBoundingClientRect().width) continue;
    const item = itemOf(b, 3);
    if (!item) continue;
    let v = null;
    for (let e = item.parentElement; e && e !== document.body && !v; e = e.parentElement) v = e.querySelector('video');
    if (!v) continue;
    // Reels 的分享在视频旁边竖的那一列；横着的（作者那一行之类）不要
    if (horizontal(item.parentElement, item)) continue;
    out.push({ bar: item.parentElement, parent: item.parentElement, after: item, videos: [v], style: 'col', side: 'left', icon: 'line', ref: item });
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
