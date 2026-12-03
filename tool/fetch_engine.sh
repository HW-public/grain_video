#!/bin/bash
# 拉取 grain_engine 发布产物并解压到 .deps/grain_engine。
#
# 版本来源（优先从高到低）：
#   1. 环境变量 GRAIN_ENGINE_VERSION
#   2. 仓库根 .engine-version 文件
#
# 产物来源：
#   - 环境变量 GRAIN_ENGINE_TARBALL 指定本地 tar.gz（离线/联调用）
#   - 否则从 grain_engine 的 GitHub Release 下载：
#       https://github.com/HW-public/grain_engine/releases/download/v<ver>/grain_engine-<ver>.tar.gz
#     失败时自动回退 ghfast.top 镜像。
#
# 校验：设置 GRAIN_ENGINE_SHA256 时校验产物哈希。
set -euo pipefail

cd "$(dirname "$0")/.."

VER="${GRAIN_ENGINE_VERSION:-}"
if [ -z "$VER" ] && [ -f .engine-version ]; then
  VER="$(tr -d ' \r\n' < .engine-version)"
fi
[ -n "$VER" ] || { echo "未指定引擎版本（.engine-version 或 GRAIN_ENGINE_VERSION）" >&2; exit 1; }

NAME="grain_engine-$VER.tar.gz"
DEST=".deps/grain_engine"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if [ -n "${GRAIN_ENGINE_TARBALL:-}" ]; then
  SRC="$GRAIN_ENGINE_TARBALL"
  echo "使用本地产物: $SRC"
  cp "$SRC" "$TMP/$NAME"
  SRC="$TMP/$NAME"
else
  SRC="$TMP/$NAME"
  URLS=(
    "https://github.com/HW-public/grain_engine/releases/download/v$VER/$NAME"
    "https://ghfast.top/https://github.com/HW-public/grain_engine/releases/download/v$VER/$NAME"
  )
  ok=0
  for url in "${URLS[@]}"; do
    if curl -fL --retry 3 --retry-delay 2 --retry-all-errors --connect-timeout 10 --max-time 180 -o "$SRC" "$url"; then ok=1; break; fi
    echo "下载失败，尝试下一个源: $url" >&2
  done
  [ "$ok" = 1 ] || { echo "从所有源下载失败（版本 $VER）" >&2; exit 1; }
fi

if [ -n "${GRAIN_ENGINE_SHA256:-}" ]; then
  actual=$(sha256sum "$SRC" | cut -d' ' -f1)
  if [ "$actual" != "$GRAIN_ENGINE_SHA256" ]; then
    echo "校验失败：期望 $GRAIN_ENGINE_SHA256，实际 $actual" >&2
    exit 1
  fi
fi

mkdir -p .deps
rm -rf "$DEST"
tar -xzf "$SRC" -C .deps
[ -d "$DEST" ] || { echo "解压后未找到 $DEST" >&2; exit 1; }

echo "引擎 $VER 已就绪: $DEST"
echo "下一步: flutter pub get"
