//! 从浏览器地址栏、网页上把链接拖进窗口（2026-11-30，参考 sdown）：拖的是哪条链接。
//!
//! Tauri 接管了窗口的系统拖放（拖文件进来要它给的路径），各平台拖链接进来时的样子不一样（看过 wry 0.57 的源码）：
//! - macOS：Tauri 照样发拖放事件，但路径是空的；网页自己收不到 drop。链接在系统的「拖放剪贴板」（NSPasteboardNameDrag）里，
//!   拖的那一刻由拖的那个程序写进去，这里读它。只在 Tauri 说「拖进来一个没有路径的东西」时才读，不碰平常的剪贴板。
//! - Linux：链接当作一条「路径」（`https://…`）跟着事件来，页面自己分得出来，用不着这里。
//! - Windows：不是文件的拖放 wry 直接拒绝，没有事件，网页也收不到。只能拖文件，链接照旧粘贴（docs/DESIGN.md 第 9.2 节）。

/// 拖进来的那条链接（http / https）；不是链接、读不到时 None。同步命令（主线程上读，NSPasteboard 要在主线程）
#[tauri::command]
pub fn drag_link() -> Option<String> {
    let text = read()?;
    let text: String = text.chars().take(4096).collect();
    captae_core::detect::pick_links(&text).into_iter().next()
}

#[cfg(target_os = "macos")]
fn read() -> Option<String> {
    use objc2_app_kit::{NSPasteboard, NSPasteboardNameDrag, NSPasteboardTypeString, NSPasteboardTypeURL};
    objc2::rc::autoreleasepool(|_| {
        // SAFETY：NSPasteboardNameDrag、NSPasteboardType* 是 AppKit 导出的常量字符串，只读
        let pb = NSPasteboard::pasteboardWithName(unsafe { NSPasteboardNameDrag });
        let s = pb.stringForType(unsafe { NSPasteboardTypeURL }).or_else(|| pb.stringForType(unsafe { NSPasteboardTypeString }))?;
        Some(s.to_string())
    })
}

#[cfg(not(target_os = "macos"))]
fn read() -> Option<String> {
    None
}
