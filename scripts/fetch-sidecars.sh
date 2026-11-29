#!/usr/bin/env bash
# 准备安装包里附带的外部程序（Tauri externalBin），目前只做 macOS arm64。
#
#   yt-dlp        官方发布的 yt-dlp_macos.zip 2026.10.26（目录版，自带 Python），放在 binaries/yt-dlp/，
#                 打包后在 Contents/Resources/yt-dlp/。不用单文件版：单文件版每次启动都把自己解压成新文件，
#                 macOS 每次都要重新做安全检查，一次启动要 10 秒；目录版只在第一次检查。
#                 核对官方 SHA2-256SUMS，装了 gpg 时再用 yt-dlp 官方公钥验证 SHA2-256SUMS.sig。
#                 装好后 Captae 会自动更新它（数据目录 engines/yt-dlp/），这里的版本是兜底用的
#   deno          官方发布的 deno-aarch64-apple-darwin.zip 2.9.8（MIT），yt-dlp 解 YouTube 的 JS 验证要用。
#                 核对脚本里写死的 SHA256 和官方 .sha256sum 文件。保留 Deno 官方的代码签名，不重签
#   ffmpeg/ffprobe ffmpeg.martin-riedl.de 的 arm64 静态构建（带 libass，字幕烧录要用），校验 sha256
#   aria2c        没有官方 arm64 构建，和 Linux 版（scripts/fetch-sidecars-linux.sh）一样从官方源码包编：aria2 1.37.0，
#                 OpenSSL 3.5（LTS，no-module：legacy 提供者编进 libcrypto，不用另带模块文件）、c-ares、zlib、expat、SQLite
#                 都编成静态库链进去，只动态依赖系统自带的库。源码包都核对写死的校验值，按 MACOS_MIN 编。
#                 以前拷 Homebrew 的 aria2c 和它的动态库：Homebrew 按打包这台电脑的系统版本编（要求 macOS 26、27），
#                 别人的 Mac 上一启动就报 Symbol not found（issue #3，macOS 15.7.8：libcares 要的 _pipe2 是 macOS 27 才有的）
#   captae        本仓库的命令行（插件宿主、MCP 服务器）
#
# 所有文件放到 apps/desktop/src-tauri/binaries/，文件名带 Tauri 要求的目标后缀。
# 用法：scripts/fetch-sidecars.sh        （已下载过的会跳过，加 --force 重新下载）
# aria2 的源码包和编译结果缓存在 target/sidecar-cache/（CAPTAE_SIDECAR_CACHE 可改），换版本才重编。
# 需要：Xcode 命令行工具、pkg-config（brew install pkg-config，只在编 aria2 时用，不进安装包）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/apps/desktop/src-tauri/binaries"
TRIPLE="aarch64-apple-darwin"
FFMPEG_BASE="https://ffmpeg.martin-riedl.de/download/macos/arm64/1789931890_9.0.2"
YTDLP_VER="2026.10.26"
YTDLP_BASE="https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VER"
DENO_VER="2.9.8"
DENO_BASE="https://github.com/denoland/deno/releases/download/v$DENO_VER"
# GitHub release 页面给的摘要（2026-11-23 核对），和官方 .sha256sum 文件两边都要对上
DENO_SHA256="9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e"
# 安装包能跑的最低系统：官方的 ffmpeg、deno 构建要求 macOS 12.0（vtool -show-build 看的 minos）。Info.plist 也写它
# （apps/desktop/src-tauri/tauri.conf.json 的 bundle.macOS.minimumSystemVersion，check-bundle.sh 核对两边一致），build-release.sh 也按它编。
# 自己编的 aria2c 按它编；最后检查所有附带程序和库要求的系统都不高于它（Homebrew 的东西要求打包这台电脑的系统版本，混进来就查得出）
MACOS_MIN="12.0"
# aria2 和它静态链进去的库：和 scripts/fetch-sidecars-linux.sh 用同一组官方源码包（地址、校验值 2026-11-24 核对），换版本两边一起换
ARIA2_VER="1.37.0"
ARIA2_URL="https://github.com/aria2/aria2/releases/download/release-$ARIA2_VER/aria2-$ARIA2_VER.tar.xz"
ARIA2_SHA256="60a420ad7085eb616cb6e2bdf0a7206d68ff3d37fb5a956dc44242eb2f79b66b"
OPENSSL_VER="3.5.9"
OPENSSL_URL="https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER/openssl-$OPENSSL_VER.tar.gz"
OPENSSL_SHA256="603f5602e2eef00d77fbd429d34dcd5822bb301757a1bc9cdb24c670f1eb859a"
CARES_VER="1.34.9"
CARES_URL="https://github.com/c-ares/c-ares/releases/download/v$CARES_VER/c-ares-$CARES_VER.tar.gz"
CARES_SHA256="9364b70a12eb59a06830fb488d9357f90100dff0d98b23ea3593a183d43e6f2f"
ZLIB_VER="1.3.2"
ZLIB_URL="https://github.com/madler/zlib/releases/download/v$ZLIB_VER/zlib-$ZLIB_VER.tar.gz"
ZLIB_SHA256="bb329a0a2cd0274d05519d61c667c062e06990d72e125ee2dfa8de64f0119d16"
EXPAT_VER="2.11.0"
EXPAT_URL="https://github.com/libexpat/libexpat/releases/download/R_${EXPAT_VER//./_}/expat-$EXPAT_VER.tar.xz"
EXPAT_SHA256="61e7614b602201c28a189dafee78f5bceaee192bbde46a930752ff09cf5542fa"
SQLITE_VER="3.54.1"
SQLITE_DIR="sqlite-autoconf-3540100"
SQLITE_URL="https://www.sqlite.org/2026/$SQLITE_DIR.tar.gz"
SQLITE_SHA3="b6ced585c750916b1052667239a12c25a7ff34e7f06e1e6e01ecb0427657d9c4"
CACHE="${CAPTAE_SIDECAR_CACHE:-$ROOT/target/sidecar-cache}"
FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "arm64" ]]; then
  echo "目前只支持在 Apple Silicon 的 macOS 上准备附带程序" >&2
  exit 1
fi

mkdir -p "$BIN"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

need() { [[ $FORCE == 1 || ! -x "$BIN/$1-$TRIPLE" ]]; }

# ---------- ffmpeg / ffprobe ----------
for tool in ffmpeg ffprobe; do
  if need "$tool"; then
    echo "下载 $tool …"
    curl -fsSL "$FFMPEG_BASE/$tool.zip" -o "$TMP/$tool.zip"
    want="$(curl -fsSL "$FFMPEG_BASE/$tool.zip.sha256" | awk '{print $1}')"
    got="$(shasum -a 256 "$TMP/$tool.zip" | awk '{print $1}')"
    if [[ "$want" != "$got" ]]; then
      echo "$tool.zip 校验失败（期望 ${want}，实际 ${got}）" >&2
      exit 1
    fi
    unzip -q -o "$TMP/$tool.zip" -d "$TMP/$tool"
    install -m 755 "$TMP/$tool/$tool" "$BIN/$tool-$TRIPLE"
  fi
done

# ---------- yt-dlp（目录版） ----------
rm -f "$BIN/yt-dlp-$TRIPLE"   # 以前放的单文件版
# 版本记在 binaries/yt-dlp.version 里，换了 YTDLP_VER 就重新下（不跑 --version：第一次运行要等安全检查）
if [[ $FORCE == 1 || ! -x "$BIN/yt-dlp/yt-dlp_macos" || "$(cat "$BIN/yt-dlp.version" 2>/dev/null)" != "$YTDLP_VER" ]]; then
  echo "下载 yt-dlp $YTDLP_VER …"
  curl -fsSL "$YTDLP_BASE/yt-dlp_macos.zip" -o "$TMP/yt-dlp.zip"
  curl -fsSL "$YTDLP_BASE/SHA2-256SUMS" -o "$TMP/SHA2-256SUMS"
  curl -fsSL "$YTDLP_BASE/SHA2-256SUMS.sig" -o "$TMP/SHA2-256SUMS.sig"
  if command -v gpg >/dev/null; then
    mkdir -m 700 "$TMP/gnupg"
    gpg --homedir "$TMP/gnupg" --quiet --import "$ROOT/crates/captae-core/assets/yt-dlp-public.key" 2>/dev/null
    if ! gpg --homedir "$TMP/gnupg" --quiet --verify "$TMP/SHA2-256SUMS.sig" "$TMP/SHA2-256SUMS" 2>/dev/null; then
      echo "SHA2-256SUMS 的签名验证没有通过" >&2
      exit 1
    fi
    echo "  SHA2-256SUMS 签名验证通过（yt-dlp 官方公钥）"
  else
    echo "  没有 gpg，跳过签名验证（只核对 SHA256）"
  fi
  want="$(awk '$2=="yt-dlp_macos.zip"{print $1}' "$TMP/SHA2-256SUMS")"
  got="$(shasum -a 256 "$TMP/yt-dlp.zip" | awk '{print $1}')"
  if [[ -z "$want" || "$want" != "$got" ]]; then
    echo "yt-dlp_macos.zip 校验失败（期望 ${want}，实际 ${got}）" >&2
    exit 1
  fi
  rm -rf "$BIN/yt-dlp"
  mkdir -p "$BIN/yt-dlp"
  unzip -q -o "$TMP/yt-dlp.zip" -d "$BIN/yt-dlp"
  echo "$YTDLP_VER" > "$BIN/yt-dlp.version"
fi
# 安装包里也记一份版本（Contents/Resources/yt-dlp/version.txt）：Captae 不运行 yt-dlp 就知道自带的是哪一版，
# 比自动更新装的新时用自带的（tools.rs 的 bundled_ytdlp_version）
echo "$YTDLP_VER" > "$BIN/yt-dlp/version.txt"

# ---------- deno（JS 运行时） ----------
if [[ $FORCE == 1 || ! -x "$BIN/deno-$TRIPLE" || "$(cat "$BIN/deno.version" 2>/dev/null)" != "$DENO_VER" ]]; then
  echo "下载 deno $DENO_VER …"
  curl -fsSL "$DENO_BASE/deno-aarch64-apple-darwin.zip" -o "$TMP/deno.zip"
  official="$(curl -fsSL "$DENO_BASE/deno-aarch64-apple-darwin.zip.sha256sum" | awk '{print $1}')"
  got="$(shasum -a 256 "$TMP/deno.zip" | awk '{print $1}')"
  if [[ "$got" != "$DENO_SHA256" || "$official" != "$DENO_SHA256" ]]; then
    echo "deno 校验失败（脚本里写的 ${DENO_SHA256}，官方 .sha256sum ${official}，实际 ${got}）" >&2
    exit 1
  fi
  unzip -q -o "$TMP/deno.zip" -d "$TMP/deno"
  install -m 755 "$TMP/deno/deno" "$BIN/deno-$TRIPLE"
  echo "$DENO_VER" > "$BIN/deno.version"
fi

# ---------- aria2c（从官方源码包编，依赖库静态链进去） ----------
sha256() { shasum -a 256 "$1" | awk '{print $1}'; }
# 下载到缓存（已有且校验对就不再下载）：fetch <地址> <缓存文件名> <sha256，可空>
fetch() {
  local url="$1" name="$2" want="${3:-}" f="$CACHE/$2"
  if [[ -f "$f" && -n "$want" && "$(sha256 "$f")" == "$want" && $FORCE == 0 ]]; then
    return 0
  fi
  echo "  下载 $name …" >&2
  curl -fsSL --retry 3 -o "$f.part" "$url"
  mv "$f.part" "$f"
  if [[ -n "$want" && "$(sha256 "$f")" != "$want" ]]; then
    echo "$name 校验失败（期望 ${want}，实际 $(sha256 "$f")）" >&2
    rm -f "$f"
    exit 1
  fi
}
build_aria2() {
  local work="$CACHE/aria2-build-$TRIPLE" prefix jobs log got
  prefix="$work/prefix"
  jobs="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
  for c in clang make perl pkg-config; do
    command -v "$c" >/dev/null || { echo "编 aria2 缺少 $c（Xcode 命令行工具：xcode-select --install；pkg-config：brew install pkg-config）" >&2; exit 1; }
  done
  rm -rf "$work"
  mkdir -p "$work/src" "$prefix/lib/pkgconfig" "$prefix/include"
  echo "  下载源码包 …"
  fetch "$ZLIB_URL" "zlib-$ZLIB_VER.tar.gz" "$ZLIB_SHA256"
  fetch "$EXPAT_URL" "expat-$EXPAT_VER.tar.xz" "$EXPAT_SHA256"
  fetch "$CARES_URL" "c-ares-$CARES_VER.tar.gz" "$CARES_SHA256"
  fetch "$OPENSSL_URL" "openssl-$OPENSSL_VER.tar.gz" "$OPENSSL_SHA256"
  fetch "$ARIA2_URL" "aria2-$ARIA2_VER.tar.xz" "$ARIA2_SHA256"
  fetch "$SQLITE_URL" "sqlite-autoconf-$SQLITE_VER.tar.gz" ""
  got="$(python3 -I -c 'import hashlib, sys; print(hashlib.sha3_256(open(sys.argv[1], "rb").read()).hexdigest())' "$CACHE/sqlite-autoconf-$SQLITE_VER.tar.gz")"
  if [[ "$got" != "$SQLITE_SHA3" ]]; then
    echo "SQLite 源码包校验失败（SHA3-256 期望 ${SQLITE_SHA3}，实际 ${got}）" >&2
    rm -f "$CACHE/sqlite-autoconf-$SQLITE_VER.tar.gz"
    exit 1
  fi
  for f in "zlib-$ZLIB_VER.tar.gz" "expat-$EXPAT_VER.tar.xz" "c-ares-$CARES_VER.tar.gz" "openssl-$OPENSSL_VER.tar.gz" "aria2-$ARIA2_VER.tar.xz" "sqlite-autoconf-$SQLITE_VER.tar.gz"; do
    tar -xf "$CACHE/$f" -C "$work/src"
  done
  log="$work/build.log"
  echo "  编译依赖库和 aria2（日志：${log}）…"
  (
    # 只用系统自带的东西和 $prefix 里刚编的静态库：清掉可能指到 Homebrew 的搜索路径。
    # 也不接 build-release.sh 传进来的 CFLAGS：那里的 -ffile-prefix-map 带着主目录的路径，OpenSSL 会把编译参数原样写进程序
    unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH PKG_CONFIG_PATH CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
    export MACOSX_DEPLOYMENT_TARGET="$MACOS_MIN"
    # 用到比 MACOS_MIN 新的系统函数直接编译失败，不让它变成别人电脑上运行时才缺的符号（issue #3）；
    # 源码路径换掉，程序里不留打包这台电脑的目录（里面有用户名）
    flags="-O2 -mmacosx-version-min=$MACOS_MIN -Werror=unguarded-availability -ffile-prefix-map=$work/src=/aria2-src"
    # 外面接了 ||，这里面 set -e 不起作用：每一步失败都要自己 exit 1
    set -x
    (cd "$work/src/zlib-$ZLIB_VER" && CFLAGS="$flags" ./configure --static --prefix="$prefix" && make -j"$jobs" && make install) || exit 1
    (cd "$work/src/expat-$EXPAT_VER" && ./configure --prefix="$prefix" --disable-shared --enable-static \
      --without-docbook --without-examples --without-tests --without-xmlwf CFLAGS="$flags" CXXFLAGS="$flags" && make -j"$jobs" && make install) || exit 1
    (cd "$work/src/c-ares-$CARES_VER" && ./configure --prefix="$prefix" --disable-shared --enable-static --disable-tests \
      CFLAGS="$flags" && make -j"$jobs" && make install) || exit 1
    # OpenSSL：no-module，legacy 提供者编进 libcrypto；--openssldir=/etc/ssl，默认证书包就是 macOS 自带的 /etc/ssl/cert.pem。
    # 编译参数用它自己的默认值（加上 MACOSX_DEPLOYMENT_TARGET），它会把编译参数写进程序。
    # 安装前缀写一个不存在的目录（引擎、模块目录的默认值由它推出来，也写进程序），先装到 $work/stage 再拷进 $prefix
    (cd "$work/src/openssl-$OPENSSL_VER" && ./Configure darwin64-arm64-cc no-shared no-module no-tests no-docs \
      -mmacosx-version-min="$MACOS_MIN" -Werror=unguarded-availability \
      --prefix=/captae/aria2-deps --libdir=lib --openssldir=/etc/ssl && make -j"$jobs" build_sw && make install_sw DESTDIR="$work/stage") || exit 1
    cp -R "$work/stage/captae/aria2-deps/include/." "$prefix/include/" && cp -R "$work/stage/captae/aria2-deps/lib/." "$prefix/lib/" \
      && sed -i '' "s#^prefix=.*#prefix=$prefix#" "$prefix"/lib/pkgconfig/{openssl,libssl,libcrypto}.pc || exit 1
    # SQLite：只要一个静态库，直接编合并版的 sqlite3.c，pkg-config 文件自己写
    (cd "$work/src/$SQLITE_DIR" && clang $flags -DSQLITE_THREADSAFE=1 -DSQLITE_OMIT_LOAD_EXTENSION -c sqlite3.c -o sqlite3.o \
      && ar rcs "$prefix/lib/libsqlite3.a" sqlite3.o && cp sqlite3.h sqlite3ext.h "$prefix/include/") || exit 1
    printf 'prefix=%s\nlibdir=${prefix}/lib\nincludedir=${prefix}/include\nName: SQLite\nDescription: SQL database engine\nVersion: %s\nLibs: -L${libdir} -lsqlite3\nCflags: -I${includedir}\n' \
      "$prefix" "$SQLITE_VER" >"$prefix/lib/pkgconfig/sqlite3.pc" || exit 1
    # aria2：依赖都从 $prefix 拿（只有静态库），pkg-config 只看 $prefix。libc++ 用系统的；
    # 随机数用系统 Security 框架的 SecRandomCopyBytes（aria2 在 macOS 上的写法），不用 AppleTLS 时 configure 不会自己加这个框架。
    # TLS 用 OpenSSL，不用 AppleTLS（macOS 上 aria2 默认选它：底层的 Secure Transport 已经弃用，不支持 TLS 1.3）；
    # 不带 GnuTLS、libxml2（用 expat）、libssh2（SFTP 用不到）、nettle、gmp、gcrypt（OpenSSL 都有）。和 Linux 版同一套功能
    (cd "$work/src/aria2-$ARIA2_VER" && PKG_CONFIG_PATH="$prefix/lib/pkgconfig" PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" PKG_CONFIG="pkg-config --static" \
      ./configure --prefix=/usr --disable-nls --without-appletls --without-gnutls --with-openssl --without-libxml2 --with-libexpat \
        --with-sqlite3 --with-libcares --with-libz --without-libssh2 --without-libnettle --without-libgmp --without-libgcrypt \
        --without-libuv --disable-websocket \
        CFLAGS="$flags" CXXFLAGS="$flags" CPPFLAGS="-I$prefix/include" LDFLAGS="-L$prefix/lib" LIBS="-framework Security" \
      && make -j"$jobs") || exit 1
    set +x
  ) >"$log" 2>&1 || { echo "编译失败，最后 40 行：" >&2; tail -40 "$log" >&2; exit 1; }
  install -m 755 "$work/src/aria2-$ARIA2_VER/src/aria2c" "$work/aria2c"
  strip "$work/aria2c"
  echo "$ARIA2_ID" >"$work/aria2c.version"
}
# 换了任何一个源码包的版本或 MACOS_MIN 都重编
ARIA2_ID="$ARIA2_VER openssl-$OPENSSL_VER c-ares-$CARES_VER zlib-$ZLIB_VER expat-$EXPAT_VER sqlite-$SQLITE_VER macos-$MACOS_MIN"
if [[ $FORCE == 1 || ! -x "$BIN/aria2c-$TRIPLE" || "$(cat "$BIN/aria2c.version" 2>/dev/null)" != "$ARIA2_ID" ]]; then
  echo "准备 aria2c $ARIA2_VER …"
  mkdir -p "$CACHE"
  if [[ $FORCE == 1 || "$(cat "$CACHE/aria2-build-$TRIPLE/aria2c.version" 2>/dev/null)" != "$ARIA2_ID" ]]; then
    build_aria2
  else
    echo "  用缓存里编好的（$CACHE/aria2-build-$TRIPLE）"
  fi
  install -m 755 "$CACHE/aria2-build-$TRIPLE/aria2c" "$BIN/aria2c-$TRIPLE"
  echo "$ARIA2_ID" >"$BIN/aria2c.version"
fi
# 以前拷 Homebrew 版时带的动态库和 OpenSSL 模块，现在都静态链进 aria2c 了
rm -rf "$BIN/aria2-libs"

# ---------- captae 命令行 ----------
echo "编译 captae 命令行 …"
(cd "$ROOT" && cargo build --release -p captae-cli --quiet)
install -m 755 "$ROOT/target/release/captae" "$BIN/captae-$TRIPLE"

# ---------- 检查：在干净的 PATH 下、看不到 Homebrew 时都能跑 ----------
# 挡住 /opt/homebrew 和 /usr/local，模拟没装 Homebrew 的 Mac：附带程序不能悄悄用到打包这台电脑上 Homebrew 的东西
# （2026-11-24 查出来：aria2c 带的 libcrypto 把 OpenSSL 模块目录写死在 Homebrew 里，没装 Homebrew 的 Mac 上一启动就退出，原来这一步测不出来）
nobrew=()
if [[ -x /usr/bin/sandbox-exec ]]; then
  nobrew=(/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny file-read* (subpath "/opt/homebrew") (subpath "/usr/local"))')
fi
echo "检查 …"
for tool in yt-dlp deno ffmpeg ffprobe aria2c captae; do
  f="$BIN/$tool-$TRIPLE"
  [[ $tool == yt-dlp ]] && f="$BIN/yt-dlp/yt-dlp_macos"
  # yt-dlp、deno 带着官方的签名，不动；其他的没有签名，加本地签名（Apple Silicon 上没签名的程序运行不了）
  if [[ $tool != yt-dlp && $tool != deno ]]; then
    codesign --force -s - "$f" 2>/dev/null || true
  elif ! codesign -v "$f" 2>/dev/null; then
    echo "  $tool 的代码签名无效" >&2
    exit 1
  fi
  case $tool in
    ffmpeg|ffprobe) arg=-version ;;
    captae) arg=--help ;;
    *) arg=--version ;;
  esac
  if ! out="$(${nobrew[@]+"${nobrew[@]}"} env -i PATH=/usr/bin:/bin HOME="$HOME" "$f" $arg 2>&1 | head -1)"; then
    echo "  $tool 运行失败：$out" >&2
    exit 1
  fi
  printf '  %-8s %s\n' "$tool" "$out"
done
filters="$("$BIN/ffmpeg-$TRIPLE" -hide_banner -filters 2>/dev/null)"
grep -q " subtitles " <<<"$filters" || { echo "  ffmpeg 不支持字幕烧录（缺 libass）" >&2; exit 1; }

# aria2c 是这里编的：TLS 是静态链进去的 OpenSSL；只动态依赖系统自带的库；
# 没有弱引用的系统函数（用到比 MACOS_MIN 新的系统函数时，链接器把它当成弱引用，老系统上一调用就崩）；程序里没有本机主目录的路径
a="$BIN/aria2c-$TRIPLE"
av="$("$a" --version 2>&1)"
# aria2 按 OpenSSL 1.x 的老格式解析版本号，3.5.9 显示成「OpenSSL/3.5.0i」，所以只比主次版本
grep -q "OpenSSL/${OPENSSL_VER%.*}\." <<<"$av" || { echo "  aria2c 的 TLS 库不对：$(grep -i -E 'ssl|tls' <<<"$av" | head -2 | tr '\n' ' ')" >&2; exit 1; }
bad="$(otool -L "$a" | tail -n +2 | awk '{print $1}' | grep -v -E '^(/usr/lib/|/System/Library/)' || true)"
[[ -z "$bad" ]] || { echo "  aria2c 动态依赖了系统以外的库：$(tr '\n' ' ' <<<"$bad")" >&2; exit 1; }
weak="$(nm -m "$a" | awk '$1 == "(undefined)" && $2 == "weak" {print $4}' | tr '\n' ' ')"
[[ -z "$weak" ]] || { echo "  aria2c 里有弱引用的系统函数（比 macOS $MACOS_MIN 新？）：$weak" >&2; exit 1; }
n="$(strings -a "$a" | grep -E '/Users/[^/[:space:]]+/' | grep -c -v '/Users/Shared/' || true)"
[[ "${n:-0}" == 0 ]] || { echo "  aria2c 里有 $n 处本机主目录的路径（里面有用户名）" >&2; exit 1; }
echo "  aria2c 只动态依赖系统的库：$(otool -L "$a" | tail -n +2 | awk '{print $1}' | xargs -n1 basename | tr '\n' ' ')"

# 所有程序和库要求的系统都不能高于 MACOS_MIN（看 arm64 那份；老的 LC_VERSION_MIN_MACOSX 也认）
# 不接 head：pipefail 下 awk 被 head 提前关掉管道会算失败，set -e 时整个脚本悄悄退出
minos_of() { vtool -arch arm64 -show-build "$1" 2>/dev/null | awk '$1 == "cmd" {c = $2} m == "" && ((c == "LC_BUILD_VERSION" && $1 == "minos") || (c == "LC_VERSION_MIN_MACOSX" && $1 == "version")) {m = $2} END {print m}' || true; }
newer() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, "."); split(b, y, "."); for (i = 1; i <= 3; i++) { if (x[i] + 0 != y[i] + 0) exit !(x[i] + 0 > y[i] + 0) } exit 1 }'; }
too_new=""
nmach=0
while IFS= read -r -d '' f; do
  [[ "$(file -b "$f")" == *Mach-O* ]] || continue
  nmach=$((nmach + 1))
  m="$(minos_of "$f")"
  if [[ -z "$m" ]] || newer "$m" "$MACOS_MIN"; then too_new="$too_new ${f#"$BIN"/}（${m:-看不出}）"; fi
done < <(find "$BIN" -path "$BIN/linux" -prune -o -path "$BIN/windows" -prune -o -type f -print0)
[[ -z "$too_new" ]] || { echo "  这些要求的系统比 macOS $MACOS_MIN 新，老一点的 Mac 上运行不了：$too_new" >&2; exit 1; }
echo "  $nmach 个程序和库要求的系统都不高于 macOS $MACOS_MIN"
echo "完成：$BIN"
