#!/usr/bin/env bash
# install-env.sh — 环境安装（uv 优先，pip 回退）
#
# 对齐 openvino-dev-samples/local-ai-skill-authoring 的 install-env.ps1 契约（Linux 适配版）：
#   1. 找到或安装 uv
#   2. uv venv --python <version> <venv-dir>
#   3. uv pip install -r requirements.txt
#
# 用独立 venv（~/.openvino/venv/<venv_name>/）而非系统 python，
# 避免 OpenVINO 依赖影响系统环境。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

BASE_DIR="${OPENVINO_BASE_DIR:-/mnt/workspace/.openvino}"
VENV_DIR="$BASE_DIR/venv/va-video-understand"
REQ_FILE="$SKILL_DIR/requirements.txt"
PY_VERSION="3.11"

mkdir -p "$BASE_DIR/venv" "$BASE_DIR/models" "$BASE_DIR/temp" "$BASE_DIR/log"

# ---------- 1. 找 uv ----------
UV_BIN=""
if command -v uv &>/dev/null; then
    UV_BIN="uv"
elif [ -x "$HOME/.local/bin/uv" ]; then
    UV_BIN="$HOME/.local/bin/uv"
fi

if [ -z "$UV_BIN" ]; then
    echo "  ℹ️  未找到 uv，尝试安装..."
    if curl -LsSf https://astral.sh/uv/install.sh | sh >/dev/null 2>&1; then
        UV_BIN="$HOME/.local/bin/uv"
        echo "  ✅ uv 安装完成"
    else
        echo "  ⚠️  uv 安装失败，回退到系统 python3 + pip"
    fi
fi

# ---------- 2. 创建 venv ----------
if [ ! -x "$VENV_DIR/bin/python" ]; then
    echo "  创建 venv: $VENV_DIR"
    if [ -n "$UV_BIN" ]; then
        "$UV_BIN" venv --python "$PY_VERSION" "$VENV_DIR" 2>&1 | tail -2
    else
        python3 -m venv "$VENV_DIR"
    fi
else
    echo "  ✅ venv 已存在: $VENV_DIR"
fi

# ---------- 3. 安装依赖 ----------
if [ ! -f "$REQ_FILE" ]; then
    echo "  ❌ 找不到 requirements.txt: $REQ_FILE"
    exit 1
fi

echo "  安装依赖（首次约需数分钟）..."
if [ -n "$UV_BIN" ]; then
    "$UV_BIN" pip install --python "$VENV_DIR/bin/python" \
        -r "$REQ_FILE" 2>&1 | tail -6
else
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$REQ_FILE" 2>&1 | tail -6
fi

# ---------- 4. 验证关键包 ----------
echo "  验证关键包:"
"$VENV_DIR/bin/python" - <<'PYEOF'
import importlib
for pkg, label in [("openvino", "OpenVINO"), ("onnxruntime", "ONNX Runtime"),
                   ("numpy", "numpy"), ("soundfile", "soundfile"),
                   ("PIL", "Pillow"), ("modelscope", "modelscope")]:
    try:
        importlib.import_module(pkg)
        print(f"    ✅ {label}")
    except ImportError:
        print(f"    ❌ {label} 未安装")
PYEOF

echo "  ✅ 环境就绪: $VENV_DIR"
