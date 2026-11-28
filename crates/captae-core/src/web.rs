//! 存网页、复刻整站：浏览器插件交来的文件放进素材库（docs/DESIGN.md 第 8 节「存网页」）。
//!
//! 插件经插件宿主一块一块地写进暂存文件夹 `<data>/incoming/<会话>/`（`put`，宿主一条消息最多 8 MB），
//! 写完发一次 `import`：宿主转给桌面端，桌面端把文件挪进「文稿 › Captae」（设置里改过保存位置就放那里），加进素材库。
//! 素材库里的 `kind`：`page`（存网页，一个 .html）、`site`（复刻整站，一个文件夹，回放见 site.rs）。
//! 整站的 `format` 写页数（`"12"`）：表结构不改，界面和 AI 助手按种类读它（见 DESIGN 第 6 节）。

use crate::library::NewAsset;
use crate::queue::{site_label, Core};
use crate::util::{safe_name, unique_path};
use crate::{Event, Paths};
use anyhow::{anyhow, bail, Context, Result};
use serde::{Deserialize, Serialize};
use std::io::Write;
use std::path::{Component, Path, PathBuf};

/// 暂存文件夹的根
pub fn incoming(paths: &Paths) -> PathBuf {
    paths.data.join("incoming")
}

/// 会话编号是插件生成的 UUID：只许字母、数字和连字符
fn session_dir(paths: &Paths, session: &str) -> Result<PathBuf> {
    if session.len() < 8 || session.len() > 64 || !session.chars().all(|c| c.is_ascii_alphanumeric() || c == '-') {
        bail!("bad session");
    }
    Ok(incoming(paths).join(session))
}

/// 会话里的相对路径：不许绝对路径、`..`、盘符，最长 400 个字符
fn safe_rel(path: &str) -> Result<PathBuf> {
    let p = Path::new(path);
    if path.is_empty() || path.len() > 400 || p.components().any(|c| !matches!(c, Component::Normal(_))) {
        bail!("bad path");
    }
    Ok(p.to_path_buf())
}

/// 写一块。append 为假时从头写（同一个文件的第一块）
pub fn put(paths: &Paths, session: &str, path: &str, data: &[u8], append: bool) -> Result<()> {
    let f = session_dir(paths, session)?.join(safe_rel(path)?);
    if let Some(d) = f.parent() {
        std::fs::create_dir_all(d)?;
    }
    let mut o = std::fs::OpenOptions::new().create(true).write(true).append(append).truncate(!append).open(&f)?;
    o.write_all(data)?;
    Ok(())
}

/// 插件取消了：暂存的文件马上删掉
pub fn cancel(paths: &Paths, session: &str) -> Result<()> {
    let d = session_dir(paths, session)?;
    if d.exists() {
        std::fs::remove_dir_all(d)?;
    }
    Ok(())
}

/// 一天以前没交完的暂存会话删掉（插件中途被关、取消了的）。宿主启动时调
pub fn clean_incoming(paths: &Paths) {
    let Ok(rd) = std::fs::read_dir(incoming(paths)) else { return };
    let day = std::time::Duration::from_secs(24 * 3600);
    for e in rd.flatten() {
        let old = e.metadata().and_then(|m| m.modified()).ok().and_then(|t| t.elapsed().ok()).is_some_and(|d| d > day);
        if old {
            let _ = std::fs::remove_dir_all(e.path());
        }
    }
}

/// 插件交来的说明
#[derive(Debug, Default, Clone, Deserialize)]
#[serde(default)]
pub struct WebMeta {
    /// 网页标题
    pub title: String,
    /// 网址
    pub url: String,
    /// 正文开头一段（简介、全文检索用）
    pub desc: String,
    /// 文件名（插件按标题起好的，这里再过一遍 safe_name）
    pub name: String,
    /// 复刻整站录了几页
    pub pages: u32,
}

/// 文件夹里所有文件加起来多大
fn dir_size(d: &Path) -> u64 {
    let Ok(rd) = std::fs::read_dir(d) else { return 0 };
    rd.flatten().map(|e| match e.file_type() {
        Ok(t) if t.is_dir() => dir_size(&e.path()),
        Ok(_) => e.metadata().map(|m| m.len()).unwrap_or(0),
        Err(_) => 0,
    }).sum()
}

fn copy_dir(from: &Path, to: &Path) -> Result<()> {
    std::fs::create_dir_all(to)?;
    for e in std::fs::read_dir(from)?.flatten() {
        let t = to.join(e.file_name());
        if e.file_type()?.is_dir() { copy_dir(&e.path(), &t)? } else { std::fs::copy(e.path(), &t).map(|_| ())? }
    }
    Ok(())
}

/// 挪文件夹：同一块磁盘直接改名，不同磁盘复制再删
fn move_dir(from: &Path, to: &Path) -> Result<()> {
    if std::fs::rename(from, to).is_ok() {
        return Ok(());
    }
    copy_dir(from, to).with_context(|| format!("copy {}", from.display()))?;
    let _ = std::fs::remove_dir_all(from);
    Ok(())
}

/// 同名的文件夹已经有了就加「 (2)」「 (3)」（名字里常有点，不能按扩展名拆）
fn unique_dir(p: PathBuf) -> PathBuf {
    if !p.exists() {
        return p;
    }
    let name = p.file_name().map(|s| s.to_string_lossy().to_string()).unwrap_or_default();
    let parent = p.parent().map(Path::to_path_buf).unwrap_or_default();
    (2..).map(|n| parent.join(format!("{name} ({n})"))).find(|c| !c.exists()).unwrap()
}

/// 挪文件：同一块磁盘直接改名，不同磁盘复制再删
fn move_file(from: &Path, to: &Path) -> Result<()> {
    if std::fs::rename(from, to).is_ok() {
        return Ok(());
    }
    std::fs::copy(from, to).with_context(|| format!("copy {}", from.display()))?;
    let _ = std::fs::remove_file(from);
    Ok(())
}

/// 本机 magpie 的模型网关（各家 coding agent 的模型、账号都在 magpie 里；本机程序不用 key 就能调 OpenAI 格式的接口）。
/// 地址写在 `~/.config/magpie/gateway.json` 的 `addr`（`[::]:3425` 这种，0.0.0.0 和 :: 都换成 127.0.0.1）；环境变量 `MAGPIE_ADDR` 优先。
/// 没装、没开时返回 None（插件不出「用 AI 复刻」）
pub fn magpie_gateway() -> Option<String> {
    let addr = std::env::var("MAGPIE_ADDR").ok().filter(|s| !s.is_empty()).or_else(|| {
        let f = directories::BaseDirs::new()?.home_dir().join(".config/magpie/gateway.json");
        let v: serde_json::Value = serde_json::from_slice(&std::fs::read(f).ok()?).ok()?;
        v["addr"].as_str().map(str::to_string)
    })?;
    let a = addr.trim_start_matches("http://").trim_start_matches("https://").trim_end_matches('/');
    let port: u16 = a.rsplit(':').next()?.parse().ok()?;
    let host = a[..a.len() - port.to_string().len() - 1].trim_matches(|c| c == '[' || c == ']');
    let host = if host.is_empty() || host == "0.0.0.0" || host == "::" { "127.0.0.1" } else { host };
    Some(format!("http://{host}:{port}"))
}

/// 素材库里的一个复刻的整站（插件的 AI 复刻页列出来选）
#[derive(Debug, Clone, Serialize)]
pub struct SiteItem {
    pub id: i64,
    pub title: String,
    pub url: String,
    pub pages: u32,
    pub when: String,
    /// AI 复刻的工程已经有了
    pub project: bool,
}

/// AI 写的工程里的一个文件：文字（text）或者二进制（b64）
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(default)]
pub struct ProjectFile {
    pub path: String,
    pub text: Option<String>,
    pub b64: Option<String>,
}

/// 从录下的文件复制到工程里：按原网址找（`recorded_file`），放到 to
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(default)]
pub struct ProjectCopy {
    pub url: String,
    pub to: String,
}

impl Core {
    /// 素材库里所有复刻的整站，最新的在前
    pub fn sites(&self) -> Result<Vec<SiteItem>> {
        let (items, _) = self.lib.query(&crate::library::Query { kind: Some("site".into()), limit: Some(500), ..Default::default() })?;
        Ok(items
            .into_iter()
            .map(|a| SiteItem { project: a.path.join("project/index.html").is_file(), pages: a.fmt.parse().unwrap_or(1), when: a.when, url: a.page, title: a.title, id: a.id })
            .collect())
    }

    /// 复刻的整站的文件夹
    fn site_dir(&self, id: i64) -> Result<PathBuf> {
        let a = self.lib.get(id)?.ok_or_else(|| anyhow!(crate::tr!("素材库里没有这一条")))?;
        if a.kind != "site" {
            bail!("not a site");
        }
        Ok(a.path)
    }

    /// AI 复刻的工程（`<整站文件夹>/project/`）在不在：在就返回它的文件夹
    pub fn site_project_dir(&self, id: i64) -> Result<Option<PathBuf>> {
        let d = self.site_dir(id)?.join("project");
        Ok(d.join("index.html").is_file().then_some(d))
    }

    /// 写 AI 复刻的工程：clear 为真时先清空 project/；files 写进去，copies 从录下的文件复制（图片、字体）。返回复制成了几个
    pub fn write_site_project(&self, id: i64, clear: bool, files: &[ProjectFile], copies: &[ProjectCopy]) -> Result<usize> {
        let dir = self.site_dir(id)?;
        let out = dir.join("project");
        if clear && out.exists() {
            std::fs::remove_dir_all(&out)?;
        }
        std::fs::create_dir_all(&out)?;
        for f in files {
            let to = out.join(safe_rel(&f.path)?);
            if let Some(d) = to.parent() {
                std::fs::create_dir_all(d)?;
            }
            let data = match (&f.text, &f.b64) {
                (Some(t), _) => t.as_bytes().to_vec(),
                (None, Some(b)) => {
                    use base64::Engine;
                    base64::engine::general_purpose::STANDARD.decode(b).context("bad base64")?
                }
                _ => Vec::new(),
            };
            std::fs::write(to, data)?;
        }
        let m = crate::site::Manifest::load(&dir)?;
        let mut n = 0;
        for c in copies {
            let (Some(from), Ok(rel)) = (crate::site::recorded_file(&dir, &m, &c.url), safe_rel(&c.to)) else { continue };
            let to = out.join(rel);
            if let Some(d) = to.parent() {
                std::fs::create_dir_all(d)?;
            }
            if std::fs::copy(&from, &to).is_ok() {
                n += 1;
            }
        }
        Ok(n)
    }

    /// 网页、整站存到哪：设置里改过保存位置就放那里，没改过放「文稿 › Captae」
    pub fn web_dir(&self) -> PathBuf {
        let s = self.settings();
        if s.save_dir.is_empty() { self.paths.documents.clone() } else { PathBuf::from(s.save_dir) }
    }

    /// 打开一个复刻的整站：起回放服务（site.rs），返回第一页在本机的地址
    pub async fn open_site(&self, id: i64) -> Result<String> {
        let a = self.lib.get(id)?.ok_or_else(|| anyhow!(crate::tr!("素材库里没有这一条")))?;
        if a.kind != "site" {
            bail!("not a site");
        }
        crate::site::open(&a.path).await
    }

    /// 插件交来的一次存网页 / 复刻整站放进素材库，返回素材编号
    pub fn import_web(&self, session: &str, kind: &str, meta: &WebMeta) -> Result<i64> {
        let dir = session_dir(&self.paths, session)?;
        if !dir.is_dir() {
            bail!("no such session");
        }
        let out_dir = self.web_dir();
        std::fs::create_dir_all(&out_dir)?;
        std::fs::create_dir_all(&self.paths.thumbs)?;
        let name = safe_name(if meta.name.trim().is_empty() { &meta.title } else { &meta.name });
        let title = if meta.title.trim().is_empty() { name.clone() } else { meta.title.trim().to_string() };
        let thumb_src = dir.join("thumb.jpg");
        let thumb = if thumb_src.is_file() {
            let t = self.paths.thumbs.join(format!("web-{}.jpg", crate::util::now_ms()));
            move_file(&thumb_src, &t).ok().map(|_| t)
        } else {
            None
        };
        let (path, size, format) = match kind {
            "page" => {
                let src = dir.join("page.html");
                if !src.is_file() {
                    bail!("page.html missing");
                }
                let to = unique_path(out_dir.join(format!("{name}.html")));
                move_file(&src, &to)?;
                let size = std::fs::metadata(&to).map(|m| m.len()).unwrap_or(0);
                (to, size, "HTML".to_string())
            }
            "site" => {
                if !dir.join(crate::site::MANIFEST).is_file() {
                    bail!("{} missing", crate::site::MANIFEST);
                }
                // 文件夹名：网页标题 + 日期
                let day = time::OffsetDateTime::now_local().unwrap_or_else(|_| time::OffsetDateTime::now_utc()).date();
                let to = unique_dir(out_dir.join(safe_name(&format!("{name} {day}"))));
                move_dir(&dir, &to)?;
                let size = dir_size(&to);
                (to, size, meta.pages.max(1).to_string())
            }
            _ => return Err(anyhow!("unknown kind {kind}")),
        };
        let a = NewAsset {
            kind: kind.into(),
            title,
            description: meta.desc.chars().take(4000).collect(),
            source_url: meta.url.clone(),
            page_url: meta.url.clone(),
            site: site_label(&meta.url, None, None),
            path,
            format,
            size,
            thumb,
            ..Default::default()
        };
        let id = self.lib.add(&a)?;
        let _ = std::fs::remove_dir_all(&dir);
        self.emit(Event::Library);
        Ok(id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_bad_paths() {
        let d = tempfile::tempdir().unwrap();
        let p = Paths::portable(d.path());
        assert!(put(&p, "../x", "a.html", b"x", false).is_err());
        assert!(put(&p, "abcdefgh-1234", "../a.html", b"x", false).is_err());
        assert!(put(&p, "abcdefgh-1234", "/etc/a", b"x", false).is_err());
        put(&p, "abcdefgh-1234", "files/a.css", b"ab", false).unwrap();
        put(&p, "abcdefgh-1234", "files/a.css", b"cd", true).unwrap();
        assert_eq!(std::fs::read(incoming(&p).join("abcdefgh-1234/files/a.css")).unwrap(), b"abcd");
        put(&p, "abcdefgh-1234", "files/a.css", b"z", false).unwrap();
        assert_eq!(std::fs::read(incoming(&p).join("abcdefgh-1234/files/a.css")).unwrap(), b"z");
    }

    #[tokio::test]
    async fn imports_a_page() {
        let d = tempfile::tempdir().unwrap();
        let paths = Paths::portable(d.path());
        paths.ensure().unwrap();
        let core = Core::open(crate::Options { paths: paths.clone(), sidecar_dir: None, restore: false }).await.unwrap();
        let s = "0f3c9a1e-aaaa-bbbb-cccc-1234567890ab";
        put(&paths, s, "page.html", "<!DOCTYPE html><title>你好</title>".as_bytes(), false).unwrap();
        put(&paths, s, "thumb.jpg", b"\xff\xd8\xff", false).unwrap();
        let meta = WebMeta { title: "你好 / 世界".into(), url: "https://example.com/a?b=1".into(), desc: "正文".into(), name: "你好 / 世界".into(), ..Default::default() };
        let id = core.import_web(s, "page", &meta).unwrap();
        let a = core.lib.get(id).unwrap().unwrap();
        assert_eq!(a.kind, "page");
        assert_eq!(a.title, "你好 / 世界");
        assert!(a.path.ends_with("你好 _ 世界.html"), "{:?}", a.path);
        assert!(std::path::Path::new(&a.path).starts_with(&paths.documents));
        assert!(a.thumb.is_some());
        assert!(!incoming(&paths).join(s).exists());
        // 同名再存一份：不覆盖
        put(&paths, s, "page.html", b"<p>2</p>", false).unwrap();
        let id2 = core.import_web(s, "page", &meta).unwrap();
        assert!(core.lib.get(id2).unwrap().unwrap().path.ends_with("你好 _ 世界 (2).html"));
    }

    #[tokio::test]
    async fn imports_a_site_and_opens_it() {
        let d = tempfile::tempdir().unwrap();
        let paths = Paths::portable(d.path());
        paths.ensure().unwrap();
        let core = Core::open(crate::Options { paths: paths.clone(), sidecar_dir: None, restore: false }).await.unwrap();
        let s = "1f3c9a1e-aaaa-bbbb-cccc-1234567890ab";
        let m = serde_json::json!({"version": 1, "origin": "https://ex.com", "start": "https://ex.com/a?b=1", "title": "Ex",
            "pages": [{"url": "https://ex.com/a?b=1", "title": "Ex", "snapshot": "", "shot": ""}],
            "entries": [{"m": "GET", "u": "https://ex.com/a?b=1", "s": 200, "t": "text/html", "f": "files/ex.com/a/index.html"}]});
        put(&paths, s, "files/ex.com/a/index.html", b"<p>a</p>", false).unwrap();
        put(&paths, s, crate::site::MANIFEST, m.to_string().as_bytes(), false).unwrap();
        put(&paths, s, "thumb.jpg", b"\xff\xd8\xff", false).unwrap();
        let meta = WebMeta { title: "Ex.com · 首页".into(), url: "https://ex.com/a?b=1".into(), name: "Ex.com · 首页".into(), pages: 3, ..Default::default() };
        let id = core.import_web(s, "site", &meta).unwrap();
        let a = core.lib.get(id).unwrap().unwrap();
        assert_eq!((a.kind.as_str(), a.fmt.as_str(), a.bytes > 0), ("site", "3", true));
        assert!(a.path.is_dir() && a.path.join("files/ex.com/a/index.html").is_file() && !a.path.join("thumb.jpg").exists());
        assert!(a.path.file_name().unwrap().to_string_lossy().starts_with("Ex.com · 首页 20"), "{:?}", a.path);
        assert!(a.thumb.is_some() && !incoming(&paths).join(s).exists());
        // 同名再复刻一次：加 (2)，不按点拆
        put(&paths, s, crate::site::MANIFEST, m.to_string().as_bytes(), false).unwrap();
        let id2 = core.import_web(s, "site", &meta).unwrap();
        assert!(core.lib.get(id2).unwrap().unwrap().path.file_name().unwrap().to_string_lossy().ends_with(" (2)"));
        // 打开：回放服务的地址，带着第一页的路径和参数
        let url = core.open_site(id).await.unwrap();
        assert!(url.starts_with("http://127.0.0.1:") && url.ends_with("/a?b=1"), "{url}");
        assert!(core.open_site(9999).await.is_err());
        // 取消：暂存的马上删
        put(&paths, s, "files/x", b"x", false).unwrap();
        cancel(&paths, s).unwrap();
        assert!(!incoming(&paths).join(s).exists());
        // 整站列表、AI 复刻的工程
        let list = core.sites().unwrap();
        assert_eq!((list.len(), list[0].pages, list[0].project), (2, 3, false));
        assert!(core.site_project_dir(id).unwrap().is_none());
        let files = vec![ProjectFile { path: "index.html".into(), text: Some("<p>新</p>".into()), b64: None }, ProjectFile { path: "assets/s1.svg".into(), text: Some("<svg/>".into()), b64: None }];
        let copies = vec![ProjectCopy { url: "https://ex.com/a?b=1".into(), to: "assets/a.html".into() }, ProjectCopy { url: "https://none.example/x".into(), to: "assets/x".into() }];
        assert_eq!(core.write_site_project(id, true, &files, &copies).unwrap(), 1);
        let pd = core.site_project_dir(id).unwrap().unwrap();
        assert_eq!(std::fs::read_to_string(pd.join("assets/a.html")).unwrap(), "<p>a</p>");
        assert!(core.write_site_project(id, false, &[ProjectFile { path: "../x".into(), text: Some("x".into()), b64: None }], &[]).is_err());
        assert!(core.sites().unwrap().iter().any(|s| s.id == id && s.project));
        // 再写一轮、先清空：上一轮的文件不留
        core.write_site_project(id, true, &[ProjectFile { path: "index.html".into(), text: Some("<p>2</p>".into()), b64: None }], &[]).unwrap();
        assert!(!pd.join("assets").exists());
    }

    #[test]
    fn finds_magpie() {
        std::env::set_var("MAGPIE_ADDR", "[::]:3425");
        assert_eq!(magpie_gateway().as_deref(), Some("http://127.0.0.1:3425"));
        std::env::set_var("MAGPIE_ADDR", "127.0.0.1:4000");
        assert_eq!(magpie_gateway().as_deref(), Some("http://127.0.0.1:4000"));
        std::env::set_var("MAGPIE_ADDR", "0.0.0.0:3425");
        assert_eq!(magpie_gateway().as_deref(), Some("http://127.0.0.1:3425"));
        std::env::remove_var("MAGPIE_ADDR");
    }
}
