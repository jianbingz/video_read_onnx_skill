#!/usr/bin/env bash
# run.sh — 固定入口脚本（FIXED NAME，宿主按此文件名调用，不可改名）
#
# 对齐 openvino-dev-samples/local-ai-skill-authoring 的 run.ps1 契约（Linux 适配版）：
#   1. 硬件检测（CPU/GPU/NPU）—— 在任何 Python 运行之前
#   2. install-env.sh 安装/校验 Python 环境
#   3. 启动 client.py 并透传用户参数
#
# 退出码 (best-practices.md):
#   0 成功 | 1 一般错误（参数/权限/硬件不支持）| 2 通信错误 | 3 模型下载中，需 --continue
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ---------- UTF-8 ----------
export LANG=C.UTF-8
export LC_ALL=C.UTF-8
export PYTHONIOENCODING=utf-8

# ---------- 0. 参数解析 ----------
CONTINUE_MODE=false
USER_ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --continue) CONTINUE_MODE=true; shift ;;
        --help|-h)
            cat <<'EOF'
用法: bash scripts/run.sh <视频路径> [选项] [--continue]

  <视频路径>      视频文件（mp4/mov/avi 等）
  --continue     模型下载未完成时，续传并继续上次未完成的请求
  --no-asr       跳过语音转写，只做画面理解
  --num-frames N 抽帧数量（默认 4；显存紧张用 4）
  --device DEV   推理设备: AUTO / GPU / NPU / CPU（默认 AUTO）
  --output FILE  结果写入文件

示例:
  bash scripts/run.sh 视频.mp4
  bash scripts/run.sh 长视频.mp4 --num-frames 8 --output result.txt
  bash scripts/run.sh --continue
EOF
            exit 0
            ;;
        *) USER_ARGS+=("$1"); shift ;;
    esac
done

echo "=== 本地音视频理解 (VA Video Understand) ==="
echo ""

# ---------- 1. 硬件检测（Python 之前）----------
echo "[1/3] 硬件检测"
DEVICE_HINT="CPU"
if [ -d /dev/dri ]; then
    DEVICE_HINT="GPU"
    echo "  ✅ 检测到 GPU (/dev/dri)"
elif [ -d /dev/accel ]; then
    DEVICE_HINT="NPU"
    echo "  ✅ 检测到 NPU (/dev/accel)"
else
    echo "  ℹ️  未检测到 GPU/NPU，使用 CPU 推理（功能完整，速度较慢）"
fi
echo "  建议设备: $DEVICE_HINT"

# ---------- 2. 环境安装/校验 ----------
echo ""
echo "[2/3] Python 环境"
if ! bash "$SCRIPT_DIR/install-env.sh"; then
    echo "❌ 环境安装失败"
    exit 1
fi

OPENVINO_BASE_DIR="${OPENVINO_BASE_DIR:-/mnt/workspace/.openvino}"
VENV_PYTHON="$OPENVINO_BASE_DIR/venv/va-video-understand/bin/python"
if [ ! -x "$VENV_PYTHON" ]; then
    echo "❌ 找不到 venv python: $VENV_PYTHON"
    exit 1
fi
echo "  ✅ venv python: $VENV_PYTHON"

# ---------- 3. 启动 client ----------
echo ""
echo "[3/3] 启动客户端"
cd "$SKILL_DIR"
if [ "$CONTINUE_MODE" = true ]; then
    exec "$VENV_PYTHON" "$SCRIPT_DIR/client.py" --continue "${USER_ARGS[@]}"
else
    exec "$VENV_PYTHON" "$SCRIPT_DIR/client.py" "${USER_ARGS[@]}"
fi
