#!/usr/bin/env bash
# install.sh — 环境安装 / 模型下载检查
# 用法: bash scripts/install.sh
set -euo pipefail

echo "=== VA Video Understand 环境安装 ==="
echo ""

# 1. 检查 Python
echo "[1/3] 检查 Python"
if command -v python3 &>/dev/null; then
    echo "  ✅ python3: $(python3 --version 2>&1)"
else
    echo "  ❌ python3 未找到，请先安装 Python 3.11+"
    exit 1
fi

# 2. 安装依赖
echo ""
echo "[2/3] 安装 Python 依赖"
echo "  执行: pip install onnxruntime transformers tokenizers numpy Pillow soundfile"
python3 -m pip install --quiet onnxruntime transformers tokenizers numpy Pillow soundfile 2>&1 | tail -3
echo "  ✅ 依赖安装完成"

# 3. 检查 ffmpeg
echo ""
echo "[3/3] 检查 ffmpeg / ffprobe"
if command -v ffmpeg &>/dev/null && command -v ffprobe &>/dev/null; then
    echo "  ✅ ffmpeg: $(ffmpeg -version 2>&1 | head -1)"
    echo "  ✅ ffprobe: $(ffprobe -version 2>&1 | head -1)"
else
    echo "  ❌ ffmpeg/ffprobe 未找到"
    echo "  请安装: apt-get install ffmpeg  或  brew install ffmpeg"
    exit 1
fi

# 4. 模型权重检查
echo ""
echo "=== 模型权重 ==="
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODELS_DIR="$REPO_ROOT/models"

if [ -d "$MODELS_DIR" ]; then
    echo "  models/ 目录存在:"
    for m in qwen3.5-0.8b-onnx qwen3-asr-0.6b-onnx qwen3-vl-2b-onnx qwen3-vl-4b-onnx; do
        if [ -d "$MODELS_DIR/$m" ]; then
            echo "    ✅ $m"
        else
            echo "    ⚠️  $m 缺失"
        fi
    done
else
    echo "  ❌ models/ 目录不存在"
    echo ""
    echo "  模型需手动下载（用 ms 命令 / ms-hub）："
    echo "    Qwen3.5-0.8B:  ms download onnx-community/Qwen3.5-0.8B-ONNX -o models/qwen3.5-0.8b-onnx"
    echo "    Qwen3-ASR-0.6B: ms download baicai1145/Qwen3-ASR-0.6B-ONNX -o models/qwen3-asr-0.6b-onnx"
    echo "    Qwen3-VL-4B:   ms download onnx-community/Qwen3-VL-4B-Instruct-ONNX -o models/qwen3-vl-4b-onnx"
    echo "    Qwen3-VL-2B:   ms download onnx-community/Qwen3-VL-2B-Instruct-ONNX -o models/qwen3-vl-2b-onnx"
    echo ""
    echo "  最少需要: qwen3.5-0.8b-onnx + qwen3-asr-0.6b-onnx"
fi

echo ""
echo "=== 安装检查完成 ==="
