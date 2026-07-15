# codex-offline-builder

为 **Linux ARM64 (aarch64)** 构建**完全离线**的 [OpenAI Codex CLI](https://github.com/openai/codex) 安装包。

> 适用场景：目标 aarch64 Linux 服务器**已自带 Node.js (>=16, aarch64)**。本包**不捆绑** Node 运行时，运行期复用系统 `node`，包体更小。

## 它做了什么

Codex CLI 的 `bin/codex.js` 只是一个纯 JS 启动器，真正的可执行文件是 npm 上**预编译**的平台包 `@openai/codex-linux-arm64`（musl 静态链接，可在 glibc/musl 的 aarch64 Linux 上直接运行，无需编译）。

`build.sh` 把以下两部分打包成一个零网络依赖的目录：

1. Codex 主包（纯 JS 启动器）
2. Codex `linux-arm64` 平台二进制（并入主包 `vendor/` 目录）

产物经 `tar.gz` 压缩（强制 755 权限位），附带 `sha256` 校验和。

## 目录结构（产物内）

```
codex-cli-offline-linux-arm64/
├── bin/codex          # 启动器：调用系统 node + 主包 codex.js
├── lib/node_modules/@openai/codex/   # 主包 + vendor/ 平台二进制
├── install.sh         # 安装（root→/opt/codex，普通用户→~/.local/codex），含 node>=16 校验
├── uninstall.sh
└── README.md
```

## 本地构建

```sh
CODEX_VERSION=0.144.4 bash build.sh
# 产物位于 dist/codex-cli-offline-linux-arm64-v0.144.4.tar.gz
```

## 通过 GitHub Actions 构建

推送到 `main` 或在 Actions 页面手动触发（`workflow_dispatch` 可改版本）。
构建产物以 artifact 形式提供；打 `v*` tag 推送时自动发布到 Release。

## 目标机安装

```sh
tar -xzf codex-cli-offline-linux-arm64-v0.144.4.tar.gz
cd codex-cli-offline-linux-arm64
./install.sh
export OPENAI_API_KEY=sk-...
codex
```
