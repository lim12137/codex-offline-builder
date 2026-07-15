#!/usr/bin/env bash
#
# build.sh - 构建完全离线的 Codex CLI (Linux ARM64) 安装包
#
# 原理：
#   - Codex CLI 本体是纯 JS 启动器（bin/codex.js），真正可执行文件是
#     npm 上预编译的平台包 @openai/codex-linux-arm64（musl 静态链接，
#     可在 glibc/musl 的 aarch64 Linux 上直接运行）。
#   - 启动器优先 require.resolve('@openai/codex-linux-arm64/package.json')，
#     找不到时回退到主包同级的 vendor/<triple>/bin/codex。
#   - 因此我们把 arm64 平台包的 vendor 目录并入主包，并捆绑一个 Node.js
#     linux-arm64 运行时，得到零网络依赖的可执行包。
#
# 用法：
#   CODEX_VERSION=0.144.4 NODE_VERSION=v24.14.0 ./build.sh
#
set -euo pipefail

CODEX_VERSION="${CODEX_VERSION:-0.144.4}"
NODE_VERSION="${NODE_VERSION:-v24.14.0}"
NODE_TRIPLE="linux-arm64"
PKG_NAME="codex-offline-linux-arm64"
CODEX_TRIPLE="aarch64-unknown-linux-musl"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$SCRIPT_DIR/_work"
DIST="$SCRIPT_DIR/dist"
ROOT="$WORK/$PKG_NAME"

echo ">> 构建参数: codex=$CODEX_VERSION  node=$NODE_VERSION  目标=$PKG_NAME"

rm -rf "$WORK" "$DIST"
mkdir -p "$ROOT/lib/node_modules/@openai" "$ROOT/bin" "$ROOT/node" "$DIST"

# ---------------------------------------------------------------------------
echo ">> [1/4] 下载并解压 Node.js $NODE_VERSION ($NODE_TRIPLE)"
curl -fsSL "https://nodejs.org/dist/$NODE_VERSION/node-$NODE_VERSION-$NODE_TRIPLE.tar.xz" -o /tmp/node.tar.xz
tar -xJf /tmp/node.tar.xz -C "$ROOT"
mv "$ROOT/node-$NODE_VERSION-$NODE_TRIPLE"/* "$ROOT/node/"
rmdir "$ROOT/node-$NODE_VERSION-$NODE_TRIPLE"
chmod +x "$ROOT/node/bin/node"
echo "   node 就绪: $("$ROOT/node/bin/node" -v)"

# ---------------------------------------------------------------------------
echo ">> [2/4] 下载 Codex 主包 (纯 JS 启动器)"
curl -fsSL "https://registry.npmjs.org/@openai/codex/-/codex-$CODEX_VERSION.tgz" -o /tmp/codex-main.tgz
mkdir -p /tmp/cm && tar -xzf /tmp/codex-main.tgz -C /tmp/cm
cp -r /tmp/cm/package/. "$ROOT/lib/node_modules/@openai/codex/"

# ---------------------------------------------------------------------------
echo ">> [3/4] 下载 Codex linux-arm64 平台二进制，并入 vendor"
curl -fsSL "https://registry.npmjs.org/@openai/codex/-/codex-$CODEX_VERSION-linux-arm64.tgz" -o /tmp/codex-arm64.tgz
mkdir -p /tmp/ca && tar -xzf /tmp/codex-arm64.tgz -C /tmp/ca
cp -r /tmp/ca/package/vendor "$ROOT/lib/node_modules/@openai/codex/vendor"
BIN="$ROOT/lib/node_modules/@openai/codex/vendor/$CODEX_TRIPLE/bin/codex"
chmod +x "$BIN"
echo "   二进制大小: $(wc -c < "$BIN") 字节"

# ---------------------------------------------------------------------------
echo ">> [4/4] 写入启动器与安装/卸载脚本"

cat > "$ROOT/bin/codex" <<'EOF'
#!/bin/sh
# Codex 离线启动器：使用捆绑的 Node.js 运行主包启动器
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SELF_DIR/../node/bin/node" "$SELF_DIR/../lib/node_modules/@openai/codex/bin/codex.js" "$@"
EOF
chmod +x "$ROOT/bin/codex"

cat > "$ROOT/install.sh" <<'EOF'
#!/bin/sh
# 离线安装：把整个目录复制到目标位置，并把 codex 链接到 PATH
set -e
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ "$(id -u)" -eq 0 ]; then
  PREFIX="/opt/codex"
  LINK="/usr/local/bin/codex"
else
  PREFIX="$HOME/.local/codex"
  LINK="$HOME/.local/bin/codex"
  mkdir -p "$HOME/.local/bin"
fi

echo ">> 安装到 $PREFIX"
rm -rf "$PREFIX"
cp -r "$SELF_DIR" "$PREFIX"
chmod +x "$PREFIX/bin/codex" "$PREFIX/node/bin/node"
find "$PREFIX/lib/node_modules/@openai/codex/vendor" -type f -name codex -exec chmod +x {} \;

ln -sf "$PREFIX/bin/codex" "$LINK"
echo ">> 已链接 $LINK -> $PREFIX/bin/codex"
echo
echo "完成！直接在终端运行: codex"
if [ "$(id -u)" -ne 0 ]; then
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo "提示: 请将 $HOME/.local/bin 加入 PATH (例如 export PATH=\"\$HOME/.local/bin:\$PATH\")" ;;
  esac
fi
EOF
chmod +x "$ROOT/install.sh"

cat > "$ROOT/uninstall.sh" <<'EOF'
#!/bin/sh
# 卸载：删除安装目录与符号链接
if [ "$(id -u)" -eq 0 ]; then
  PREFIX="/opt/codex"; LINK="/usr/local/bin/codex"
else
  PREFIX="$HOME/.local/codex"; LINK="$HOME/.local/bin/codex"
fi
rm -f "$LINK"
rm -rf "$PREFIX"
echo ">> 已卸载 Codex 离线包"
EOF
chmod +x "$ROOT/uninstall.sh"

cat > "$ROOT/README.md" <<EOF
# Codex 离线安装包 (Linux ARM64)

包含：
- 捆绑的 Node.js $NODE_VERSION (linux-arm64)
- OpenAI Codex CLI $CODEX_VERSION (纯 JS 启动器 + 预编译 aarch64 二进制)

## 安装
\`\`\`sh
./install.sh      # root 装到 /opt/codex，普通用户装到 ~/.local/codex
\`\`\`

## 使用
\`\`\`sh
codex            # 需 OPENAI_API_KEY 环境变量
\`\`\`

## 卸载
\`\`\`sh
./uninstall.sh
\`\`\`

本包完全离线，安装与运行均不需要网络（仅 Codex 调用模型 API 时需要联网）。
EOF

# ---------------------------------------------------------------------------
ARCHIVE="$DIST/$PKG_NAME-v$CODEX_VERSION.tar.gz"
echo ">> 打包 -> $ARCHIVE"
tar -czf "$ARCHIVE" -C "$WORK" "$PKG_NAME"
echo ">> 生成校验和"
( cd "$DIST" && sha256sum "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256" )

echo
echo "== 完成 =="
ls -lh "$DIST"
cat "$ARCHIVE.sha256"
