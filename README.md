# codex-offline-builder

为 **Linux ARM64 (aarch64)** 构建 **完全离线** 的 [OpenAI Codex CLI](https://github.com/openai/codex) 安装包。

## 它做了什么

Codex CLI 的 `bin/codex.js` 只是一个纯 JS 启动器，真正的可执行文件是 npm 上**预编译**的平台包 `@openai/codex-linux-arm64`（musl 静态链接，可在 glibc/musl 的 aarch64 Linux 上直接运行，无需编译）。

本仓库的 `build.sh` 会把以下三部分打包成一个零网络依赖的目录：

1. 捆绑的 **Node.js linux-arm64** 运行时（默认 v24.14.0）
2. Codex 主包（纯 JS 启动器）
3. Codex `linux-arm64` 平台二进制（并入主包 `vendor/` 目录）

产物经 `tar.gz` 压缩，附带 `sha256` 校验和，可直接拷贝到任意离线 aarch64 Linux 机器安装使用。

## 目录结构（产物内）

```
codex-offline-linux-arm64/
├── bin/codex          # 启动器：调用捆绑 node + 主包 codex.js
├── node/              # 捆绑的 Node.js linux-arm64
├── lib/node_modules/@openai/codex/   # 主包 + vendor/ 平台二进制
├── install.sh         # 安装（root→/opt/codex，普通用户→~/.local/codex）
├── uninstall.sh
└── README.md
```

## 本地构建

```sh
CODEX_VERSION=0.144.4 NODE_VERSION=v24.14.0 bash build.sh
# 产物位于 dist/codex-offline-linux-arm64-v0.144.4.tar.gz
```

## 通过 GitHub Actions 构建

推送到 `main` 或在 Actions 页面手动触发（`workflow_dispatch` 可改版本）。
构建产物以 artifact 形式提供；打 `v*` tag 推送时自动发布到 Release。

## 目标机安装

```sh
tar -xzf codex-offline-linux-arm64-v0.144.4.tar.gz
cd codex-offline-linux-arm64
./install.sh
export OPENAI_API_KEY=sk-...
codex
```
