#!/usr/bin/env bash
# test.sh — 端到端测试（对齐 local-ai-skill-authoring 的 tests/test.ps1，Linux 适配版）
#
# 在真实硬件上跑通完整链路，覆盖：
#   T1 完整流程（ASR + VL 融合）
#   T2 仅画面理解（--no-asr）
#   T3 参数校验（缺视频 -> 退出码 1）
#   T4 模型/服务状态查询
#   T5 结果文件落盘校验
#
# 用法:
#   bash test/test.sh                 # 跑全部用例
#   bash test/test.sh T1              # 只跑指定用例
set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$TEST_DIR/.." && pwd)"
VIDEO="$TEST_DIR/storybook_final.mp4"
OUT_DIR="$TEST_DIR"
RUN_SH="$SKILL_DIR/scripts/run.sh"

export LANG=C.UTF-8
export LC_ALL=C.UTF-8
export PYTHONIOENCODING=utf-8
export PATH="$HOME/.local/bin:$PATH"

PASS=0
FAIL=0
FILTER="${1:-ALL}"

ok()   { echo "  ✅ $1"; ((PASS++)); }
bad()  { echo "  ❌ $1"; ((FAIL++)); }

should_run() { [ "$FILTER" = "ALL" ] || [ "$FILTER" = "$1" ]; }

echo "=========================================="
echo " VA Video Understand 端到端测试"
echo " 时间: $(date '+%Y-%m-%d %H:%M:%S')"
echo " 样本: $(basename "$VIDEO")"
echo "=========================================="
echo ""

# ---------- 前置检查 ----------
echo "[前置] 环境检查"
if [ ! -f "$VIDEO" ]; then
    echo "  ❌ 测试视频不存在: $VIDEO"
    exit 1
fi
DUR=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$VIDEO" 2>/dev/null)
echo "  ✅ 视频存在 (${DUR}s)"

if ! command -v ffprobe >/dev/null 2>&1; then
    echo "  ❌ ffprobe 未安装 (sudo apt-get install -y ffmpeg)"
    exit 1
fi
echo "  ✅ ffprobe 可用"
echo ""

# ---------- T1: 完整流程 ----------
if should_run T1; then
    echo "───── T1: 完整流程（ASR + VL 融合）─────"
    OUT1="$OUT_DIR/result_full.txt"
    T0=$(date +%s)
    if bash "$RUN_SH" "$VIDEO" --num-frames 4 --max-tokens 200 \
            --output "$OUT1" >"$OUT_DIR/t1_stdout.log" 2>&1; then
        EL=$(( $(date +%s) - T0 ))
        ok "退出码 0（耗时 ${EL}s）"
    else
        EC=$?
        bad "退出码 $EC（应为 0），日志见 t1_stdout.log"
        tail -5 "$OUT_DIR/t1_stdout.log" | sed 's/^/      /'
    fi

    if [ -f "$OUT1" ]; then
        ok "结果文件已生成: $(basename "$OUT1")"
        # 必须包含两段输出
        if grep -q "【语音转写】" "$OUT1"; then ok "含【语音转写】段"; else bad "缺少【语音转写】段"; fi
        if grep -q "【画面理解】" "$OUT1"; then ok "含【画面理解】段"; else bad "缺少【画面理解】段"; fi
        # 转写非空
        TLEN=$(sed -n '/【语音转写】/,/【画面理解】/p' "$OUT1" | grep -v "【" | tr -d ' \n' | wc -c)
        if [ "$TLEN" -gt 5 ]; then ok "转写内容非空（${TLEN} 字符）"; else bad "转写内容为空"; fi
        # 画面理解非空
        SLEN=$(sed -n '/【画面理解】/,$p' "$OUT1" | grep -v "【" | tr -d ' \n' | wc -c)
        if [ "$SLEN" -gt 20 ]; then ok "画面理解非空（${SLEN} 字符）"; else bad "画面理解内容过短"; fi
    else
        bad "结果文件未生成: $OUT1"
    fi
    echo ""
fi

# ---------- T2: 仅画面 ----------
if should_run T2; then
    echo "───── T2: 仅画面理解（--no-asr）─────"
    OUT2="$OUT_DIR/result_noasr.txt"
    T0=$(date +%s)
    if bash "$RUN_SH" "$VIDEO" --no-asr --num-frames 4 --max-tokens 120 \
            --output "$OUT2" >"$OUT_DIR/t2_stdout.log" 2>&1; then
        EL=$(( $(date +%s) - T0 ))
        ok "退出码 0（耗时 ${EL}s）"
    else
        bad "退出码 $?，日志见 t2_stdout.log"
        tail -5 "$OUT_DIR/t2_stdout.log" | sed 's/^/      /'
    fi
    if [ -f "$OUT2" ]; then
        ok "结果文件已生成: $(basename "$OUT2")"
        if grep -q "【画面理解】" "$OUT2"; then ok "含【画面理解】段"; else bad "缺少【画面理解】段"; fi
        if grep -q "（已跳过 ASR）" "$OUT2" || ! grep -q "姐姐\|你好" "$OUT2"; then
            ok "ASR 已跳过（无转写内容）"
        else
            bad "ASR 疑似未跳过"
        fi
    else
        bad "结果文件未生成: $OUT2"
    fi
    echo ""
fi

# ---------- T3: 参数校验 ----------
if should_run T3; then
    echo "───── T3: 参数校验（缺视频路径 -> 退出码 1）─────"
    bash "$RUN_SH" >"$OUT_DIR/t3_stdout.log" 2>&1
    EC=$?
    if [ "$EC" -eq 1 ]; then ok "退出码 1（符合约定）"; else bad "退出码 $EC（应为 1）"; fi

    bash "$RUN_SH" "/nonexistent/video.mp4" >"$OUT_DIR/t3b_stdout.log" 2>&1
    EC=$?
    if [ "$EC" -eq 1 ]; then ok "不存在文件 -> 退出码 1"; else bad "不存在文件 -> 退出码 $EC（应为 1）"; fi
    echo ""
fi

# ---------- T4: 服务状态 ----------
if should_run T4; then
    echo "───── T4: 常驻服务状态查询 ─────"
    SOCK="${OPENVINO_BASE_DIR:-/mnt/workspace/.openvino}/va-video-understand.sock"
    if [ -S "$SOCK" ]; then
        ok "Unix socket 存在（服务常驻，模型在内存）"
        PY="${OPENVINO_BASE_DIR:-/mnt/workspace/.openvino}/venv/va-video-understand/bin/python"
        if [ -x "$PY" ]; then
            ST=$(cd "${OPENVINO_BASE_DIR:-/mnt/workspace/.openvino}/temp/va-video-understand" 2>/dev/null \
                 && "$PY" -c "
import pickle,socket,sys
try:
    s=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM); s.settimeout(10)
    s.connect('$SOCK'); s.sendall(pickle.dumps({'op':'status'}))
    s.shutdown(socket.SHUT_WR)
    b=b''
    while True:
        d=s.recv(65536)
        if not d: break
        b+=d
    print(pickle.loads(b).get('state','?'))
except Exception as e:
    print('ERR:'+type(e).__name__)
" 2>/dev/null)
            if [ "$ST" = "running" ]; then ok "服务状态 running"; else bad "服务状态: $ST（应 running）"; fi
        else
            echo "  ⚠️  跳过状态查询（venv python 不存在）"
        fi
    else
        echo "  ⚠️  socket 不存在，服务未运行（可能已被回收）"
    fi
    echo ""
fi

# ---------- T5: 产物落盘 ----------
if should_run T5; then
    echo "───── T5: 产物落盘校验 ─────"
    for f in result_full.txt result_noasr.txt; do
        if [ -f "$OUT_DIR/$f" ]; then
            SZ=$(wc -c < "$OUT_DIR/$f")
            ok "$f (${SZ} bytes)"
        else
            bad "$f 缺失"
        fi
    done
    LOGDIR="${OPENVINO_BASE_DIR:-/mnt/workspace/.openvino}/log"
    if [ -d "$LOGDIR" ] && [ -n "$(ls -A "$LOGDIR" 2>/dev/null)" ]; then
        ok "日志已写入 $LOGDIR"
    else
        echo "  ⚠️  日志目录为空或不存在: $LOGDIR"
    fi
    echo ""
fi

# ---------- 汇总 ----------
echo "=========================================="
echo " 测试结果: $PASS 通过 / $FAIL 失败"
echo "=========================================="
if [ "$FAIL" -gt 0 ]; then
    exit 1
fi
echo "全部通过。产物见 test/ 目录。"
