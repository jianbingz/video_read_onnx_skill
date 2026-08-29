#!/usr/bin/env bash
# check_env.sh — 环境自检：python / 依赖 / ffmpeg / 模型权重
# 用法: bash scripts/check_env.sh
set -euo pipefail

PASS=0
FAIL=0
WARN=0

ok()   { echo "  ✅ $1"; ((PASS++)); }
bad()  { echo "  ❌ $1"; ((FAIL++)); }
warn() { echo "  ⚠️  $1"; ((WARN++)); }

echo "=== VA Video Understand 环境自检 ==="
echo ""

# 1. Python
echo "[1/4] Python"
if command -v python3 &>/dev/null; then
    PYVER=$(python3 --version 2>&1)
    ok "python3: $PYVER"
else
    bad "python3 未找到"
fi

# 2. 依赖包
echo ""
echo "[2/4] Python 依赖"
for pkg in onnxruntime transformers tokenizers numpy Pillow soundfile; do
    if python3 -c "import $pkg" 2>/dev/null; then
        ok "$pkg"
    else
        bad "$pkg 未安装"
    fi
done

# 3. ffmpeg / ffprobe
echo ""
echo "[3/4] ffmpeg / ffprobe"
for tool in ffmpeg ffprobe; do
    if command -v "$tool" &>/dev/null; then
        ok "$tool: $($tool -version 2>&1 | head -1)"
    else
        bad "$tool 未找到"
    fi
done

# 4. 模型权重
echo ""
echo "[4/4] 模型权重 (models/)"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODELS_DIR="$REPO_ROOT/models"

if [ -d "$MODELS_DIR" ]; then
    for m in qwen3.5-0.8b-onnx qwen3-asr-0.6b-onnx qwen3-vl-2b-onnx qwen3-vl-4b-onnx; do
        if [ -d "$MODELS_DIR/$m" ]; then
            ok "$m"
        else
            warn "$m 缺失（非必须，默认只用 0.8b + asr）"
        fi
    done
else
    bad "models/ 目录不存在（$MODELS_DIR）"
fi

echo ""
echo "=== 结果: $PASS 通过 / $WARN 警告 / $FAIL 失败 ==="
if [ $FAIL -gt 0 ]; then
    echo "请修复以上 ❌ 项后再运行。"
    exit 1
fi
echo "环境就绪。"
