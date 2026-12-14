#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "仅支持 macOS（当前系统：$(uname -s)）。" >&2
  exit 1
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "未检测到 Xcode 命令行工具（swiftc）。" >&2
  echo "请先在终端运行：xcode-select --install" >&2
  echo "安装完成后再重新执行本安装命令。" >&2
  exit 1
fi

REPO_TARBALL="https://github.com/Joey-jiang-log/ai-whip/archive/refs/heads/main.tar.gz"
WORK_DIR="$(mktemp -d /tmp/ai-whip-install.XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> 正在拉取 催AI 纯源码..."
curl -fsSL "$REPO_TARBALL" | tar -xz -C "$WORK_DIR"
SRC_DIR="$(find "$WORK_DIR" -maxdepth 1 -type d -name 'ai-whip-*' | head -n 1)"
if [[ -z "$SRC_DIR" || ! -f "$SRC_DIR/scripts/build-macos.sh" ]]; then
  echo "拉取源码失败，请检查网络连接后重试。" >&2
  exit 1
fi

if [[ -w "/Applications" ]]; then
  INSTALL_DIR="/Applications"
else
  INSTALL_DIR="$HOME/Applications"
  mkdir -p "$INSTALL_DIR"
fi

echo "==> 正在停止旧版 催AI（如有）并本机编译安装到 ${INSTALL_DIR}..."
pkill -x "催AI" 2>/dev/null || true
sleep 0.3

bash "$SRC_DIR/scripts/build-macos.sh" --native "$INSTALL_DIR"
open "$INSTALL_DIR/催AI.app"

echo ""
echo "安装完成：${INSTALL_DIR}/催AI.app 已启动！"
echo "1. 首次使用请按弹窗提示授予一次「辅助功能」权限。"
echo "2. 之后在任意 AI 输入框打完字，直接按 ⌃⌥↩ 原地替你骂 AI / 催 AI（按 ⌃⌥⇧↩ 升级火力）。"
