#!/usr/bin/env bash
#
# build.sh - 构建完全离线的 Codex CLI (Linux ARM64) 安装包（不含 Node 运行时）
#
# 适用场景：目标 aarch64 Linux 服务器已自带 Node.js (>=16, aarch64)。
# 本包只含 Codex CLI 本身，运行期使用系统 node。
#
# 原理：
#   - Codex CLI 本体是纯 JS 启动器（bin/codex.js），真正可执行文件是
#     npm 上预编译的平台包 @openai/codex-linux-arm64（musl 静态链接，
#     可在 glibc/musl 的 aarch64 Linux 上直接运行）。
#   - 启动器优先 require.resolve('@openai/codex-linux-arm64/package.json')，
#     找不到时回退到主包同级的 vendor/<triple>/bin/codex。
#   - 因此我们把 arm64 平台包的 vendor 目录并入主包，得到零网络依赖的包。
#
# 用法：
#   CODEX_VERSION=0.144.4 ./build.sh
#
set -euo pipefail

CODEX_VERSION="${CODEX_VERSION:-0.144.4}"
PKG_NAME="codex-cli-offline-linux-arm64"
CODEX_TRIPLE="aarch64-unknown-linux-musl"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="${BUILD_WORK:-/tmp/codex-cli-build}"
DIST="$SCRIPT_DIR/dist"
ROOT="$WORK/$PKG_NAME"

echo ">> 构建参数: codex=$CODEX_VERSION  目标=$PKG_NAME (使用系统 node)"

rm -rf "$WORK" "$DIST"
mkdir -p "$ROOT/lib/node_modules/@openai" "$ROOT/bin" "$DIST"

# ---------------------------------------------------------------------------
echo ">> [1/3] 下载并解压 Codex 主包 (纯 JS 启动器)"
curl -fsSL "https://registry.npmjs.org/@openai/codex/-/codex-$CODEX_VERSION.tgz" -o /tmp/codex-main.tgz
mkdir -p /tmp/cm && tar -xzf /tmp/codex-main.tgz -C /tmp/cm
cp -r /tmp/cm/package/. "$ROOT/lib/node_modules/@openai/codex/"

# ---------------------------------------------------------------------------
echo ">> [2/3] 下载 Codex linux-arm64 平台二进制，并入 vendor"
curl -fsSL "https://registry.npmjs.org/@openai/codex/-/codex-$CODEX_VERSION-linux-arm64.tgz" -o /tmp/codex-arm64.tgz
mkdir -p /tmp/ca && tar -xzf /tmp/codex-arm64.tgz -C /tmp/ca
cp -r /tmp/ca/package/vendor "$ROOT/lib/node_modules/@openai/codex/vendor"
echo "   二进制大小: $(wc -c < "$ROOT/lib/node_modules/@openai/codex/vendor/$CODEX_TRIPLE/bin/codex") 字节"

# ---------------------------------------------------------------------------
echo ">> [3/3] 写入启动器与安装/卸载脚本"

cat > "$ROOT/bin/codex" <<'EOF'
#!/bin/sh
# 使用目标机自带的 node 运行 Codex
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
exec node "$SELF_DIR/../lib/node_modules/@openai/codex/bin/codex.js" "$@"
EOF

cat > "$ROOT/install.sh" <<'EOF'
#!/bin/sh
set -e
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

command -v node >/dev/null 2>&1 || { echo "错误: 未找到 node，请先安装 Node.js >= 16 (aarch64)"; exit 1; }
node_major="$(node -v 2>/dev/null | sed -E 's/v([0-9]+).*/\1/')"
[ "${node_major:-0}" -ge 16 ] || { echo "错误: node 版本需 >= 16，当前 $(node -v)"; exit 1; }

if [ "$(id -u)" -eq 0 ]; then
  PREFIX="/opt/codex"; LINK="/usr/local/bin/codex"
else
  PREFIX="$HOME/.local/codex"; LINK="$HOME/.local/bin/codex"; mkdir -p "$HOME/.local/bin"
fi
echo ">> 安装到 $PREFIX"
rm -rf "$PREFIX"
cp -r "$SELF_DIR" "$PREFIX"
chmod 755 "$PREFIX/bin/codex"
find "$PREFIX/lib/node_modules/@openai/codex/vendor" -type f -name codex -exec chmod 755 {} \;
CODEX_BIN="$PREFIX/lib/node_modules/@openai/codex/vendor/aarch64-unknown-linux-musl/bin/codex"
[ -x "$CODEX_BIN" ] || { echo "错误: $CODEX_BIN 不可执行"; exit 1; }
ln -sf "$PREFIX/bin/codex" "$LINK"
echo ">> 已链接 $LINK -> $PREFIX/bin/codex"
echo; echo "完成！运行: codex   (需设置 OPENAI_API_KEY)"
if [ "$(id -u)" -ne 0 ]; then
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo "提示: 将 $HOME/.local/bin 加入 PATH (export PATH=\"\$HOME/.local/bin:\$PATH\")" ;;
  esac
fi
EOF

cat > "$ROOT/uninstall.sh" <<'EOF'
#!/bin/sh
if [ "$(id -u)" -eq 0 ]; then PREFIX="/opt/codex"; LINK="/usr/local/bin/codex"
else PREFIX="$HOME/.local/codex"; LINK="$HOME/.local/bin/codex"; fi
rm -f "$LINK"; rm -rf "$PREFIX"; echo ">> 已卸载 Codex CLI 离线包"
EOF

cat > "$ROOT/README.md" <<EOF
# Codex CLI 离线包 (Linux ARM64, 不含 Node)

包含：OpenAI Codex CLI $CODEX_VERSION 主包 + 预编译 aarch64 二进制。
使用**目标机自带的 Node.js (>=16, aarch64)** 运行。

## 前置
- aarch64 Linux，已安装 Node.js >= 16

## 安装
\`\`\`sh
./install.sh      # root 装到 /opt/codex，普通用户装到 ~/.local/codex
\`\`\`

## 使用
\`\`\`sh
export OPENAI_API_KEY=sk-...
codex
\`\`\`

## 卸载
\`\`\`sh
./uninstall.sh
\`\`\`

本包完全离线，安装与运行均不需要网络（仅 Codex 调用模型 API 时需要联网）。
EOF

ARCHIVE="$DIST/$PKG_NAME-v$CODEX_VERSION.tar.gz"
# 强制 755：Windows 构建机无法给二进制设置 exec 位，但目标机解压取 tar 内模式
tar -czf "$ARCHIVE" --mode=755 -C "$WORK" "$PKG_NAME"
( cd "$DIST" && sha256sum "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256" )

echo
echo "== 完成 =="
ls -lh "$DIST"
cat "$ARCHIVE.sha256"
