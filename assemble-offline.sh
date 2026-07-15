#!/usr/bin/env bash
# 离线组装 Codex CLI（不含 Node，使用目标机自带 node）
set -euo pipefail

CODEX_VERSION="${CODEX_VERSION:-0.144.4}"
PKG_NAME="codex-cli-offline-linux-arm64"
CODEX_TRIPLE="aarch64-unknown-linux-musl"

MAIN_TGZ="${MAIN_TGZ:-$HOME/codex-build/work/codex-main.tgz}"
ARM_TGZ="${ARM_TGZ:-$HOME/codex-build/work/codex-arm64.tgz}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="/tmp/codex-cli-build"
DIST="$SCRIPT_DIR/dist"
ROOT="$WORK/$PKG_NAME"

echo ">> 离线组装 Codex CLI: codex=$CODEX_VERSION (使用系统 node)"
[ -f "$MAIN_TGZ" ] && [ -f "$ARM_TGZ" ] || { echo "缺少缓存 tarball"; exit 1; }

rm -rf "$WORK" "$DIST"
mkdir -p "$ROOT/lib/node_modules/@openai" "$ROOT/bin" "$DIST"

echo ">> [1/3] 解压 Codex 主包"
mkdir -p /tmp/cm && tar -xzf "$MAIN_TGZ" -C /tmp/cm
cp -r /tmp/cm/package/. "$ROOT/lib/node_modules/@openai/codex/"

echo ">> [2/3] 并入 linux-arm64 平台二进制"
mkdir -p /tmp/ca && tar -xzf "$ARM_TGZ" -C /tmp/ca
cp -r /tmp/ca/package/vendor "$ROOT/lib/node_modules/@openai/codex/vendor"
BIN="$ROOT/lib/node_modules/@openai/codex/vendor/$CODEX_TRIPLE/bin/codex"
echo "   vendor codex size=$(wc -c < "$BIN")"

echo ">> [3/3] 写入启动器与脚本"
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
./install.sh        # root->/opt/codex, 普通用户->~/.local/codex
## 使用
export OPENAI_API_KEY=sk-...
codex
## 卸载
./uninstall.sh
EOF

ARCHIVE="$DIST/$PKG_NAME-v$CODEX_VERSION.tar.gz"
# 强制 755：Windows 构建机无法给二进制设置 exec 位，但目标机解压取 tar 内模式
tar -czf "$ARCHIVE" --mode=755 -C "$WORK" "$PKG_NAME"
( cd "$DIST" && sha256sum "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256" )
echo "== 完成 =="; ls -lh "$DIST"; cat "$ARCHIVE.sha256"
