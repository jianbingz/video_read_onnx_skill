#!/usr/bin/env bash
# install.sh — 环境安装（系统组件 + Python 依赖 + 模型检查）
# 支持 uv（优先）或系统 pip
# 用法: bash scripts/install.sh
set -euo pipefail

echo "=== VA Video Understand 环境安装 ==="
echo ""
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# 1. 检查系统组件
echo "[1/4] 系统组件"

# Python
if command -v python3 &>/dev/null; then
    PYVER=$(python3 --version 2>&1)
    echo "  ✅ python3: $PYVER"
    PYBIN="python3"
elif command -v uv &>/dev/null; then
    echo "  ✅ uv: $(uv --version 2>&1)"
    PYBIN="uv run python"
else
    echo "  ❌ python3 和 uv 都未找到"
    echo "  请安装: sudo apt-get install python3.11  或  curl -LsSf https://astral.sh/uv/install.sh | sh"
    exit 1
fi

# ffmpeg
if command -v ffmpeg &>/dev/null && command -v ffprobe &>/dev/null; then
    echo "  ✅ ffmpeg: $(ffmpeg -version 2>&1 | head -1)"
else
    echo "  ❌ ffmpeg/ffprobe 未找到"
    echo "  安装: sudo apt-get install -y ffmpeg"
    exit 1
fi

# 2. 检测包管理器（uv 优先）
echo ""
echo "[2/4] Python 包管理器"
USE_UV=false
if command -v uv &>/dev/null; then
    USE_UV=true
    echo "  ✅ 使用 uv: $(uv --version 2>&1)"
else
    echo "  ℹ️  未检测到 uv，使用系统 pip"
fi

# 3. 安装 Python 依赖
echo ""
echo "[3/4] 安装 Python 依赖"
REQ_FILE="$REPO_ROOT/requirements.txt"
if [ -f "$REQ_FILE" ]; then
    if [ "$USE_UV" = true ]; then
        echo "  uv pip install -r $REQ_FILE"
        uv pip install --system -r "$REQ_FILE" 2>&1 | tail -5
    else
        echo "  python3 -m pip install -r $REQ_FILE"
        python3 -m pip install --quiet -r "$REQ_FILE" 2>&1 | tail -5
    fi
    echo "  ✅ 依赖安装完成"
else
    echo "  ⚠️  requirements.txt 未找到（$REQ_FILE），跳过"
fi

# 验证关键包
echo ""
echo "  验证关键包:"
for pkg in onnxruntime transformers tokenizers numpy PIL soundfile; do
    if python3 -c "import $pkg" 2>/dev/null; then
        echo "    ✅ $pkg"
    else
        echo "    ❌ $pkg 未安装"
    fi
done

# 4. 模型权重检查
echo ""
echo "[4/4] 模型权重"
MODELS_DIR="$REPO_ROOT/models"

if [ -d "$MODELS_DIR" ]; then
    echo "  models/ 目录存在:"
    for m in qwen3.5-0.8b-onnx qwen3-asr-0.6b-onnx qwen3-vl-2b-onnx qwen3-vl-4b-onnx; do
        if [ -d "$MODELS_DIR/$m" ]; then
            echo "    ✅ $m"
        else
            echo "    ⚠️  $m 缺失（非必须，默认只用 0.8b + asr）"
        fi
    done
else
    echo "  ❌ models/ 目录不存在"
    echo ""
    echo "  模型需手动下载（用 ms 命令 / ms-hub）："
    echo "    Qwen3.5-0.8B:   ms download onnx-community/Qwen3.5-0.8B-ONNX -o models/qwen3.5-0.8b-onnx"
    echo "    Qwen3-ASR-0.6B: ms download baicai1145/Qwen3-ASR-0.6B-ONNX -o models/qwen3-asr-0.6b-onnx"
    echo "    Qwen3-VL-4B:    ms download onnx-community/Qwen3-VL-4B-Instruct-ONNX -o models/qwen3-vl-4b-onnx"
    echo "    Qwen3-VL-2B:    ms download onnx-community/Qwen3-VL-2B-Instruct-ONNX -o models/qwen3-vl-2b-onnx"
    echo ""
    echo "  最少需要: qwen3.5-0.8b-onnx + qwen3-asr-0.6b-onnx"
fi

echo ""
echo "=== 安装检查完成 ==="
