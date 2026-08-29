#!/usr/bin/env bash
# long_video.sh — 长视频分步处理（先 ASR 转写落盘，再 VL 融合）
# 适用于 >30s 的视频，避免一次性跑太久、中断丢内容
#
# 用法:
#   bash scripts/long_video.sh <视频路径> [选项]
#
# 示例:
#   bash scripts/long_video.sh 长视频.mp4
#   bash scripts/long_video.sh 长视频.mp4 --num-frames 8 --max-tokens 300
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "用法: bash scripts/long_video.sh <视频路径> [透传参数]"
    echo ""
    echo "步骤:"
    echo "  1. ASR 分片转写 → 落盘到 /tmp/va_transcript_<name>.txt"
    echo "  2. VL 融合理解（--transcript-file 复用转写，跳过 ASR）"
    echo ""
    echo "示例:"
    echo "  bash scripts/long_video.sh 长视频.mp4"
    echo "  bash scripts/long_video.sh 长视频.mp4 --num-frames 8 --max-tokens 300"
    exit 1
fi

VIDEO="$1"
shift

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

if [ ! -f "$VIDEO" ]; then
    echo "❌ 视频文件不存在: $VIDEO"
    exit 1
fi

DURATION=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$VIDEO" 2>/dev/null || echo "0")
BASENAME="$(basename "$VIDEO" .mp4)"
TRANSCRIPT="/tmp/va_transcript_${BASENAME}.txt"
OUTPUT="/tmp/va_result_${BASENAME}.txt"

echo "=========================================="
echo " 长视频分步处理"
echo " 视频: $VIDEO"
echo " 时长: ${DURATION}s"
echo " 转写: $TRANSCRIPT"
echo " 结果: $OUTPUT"
echo "=========================================="
echo ""

cd "$REPO_ROOT"

# Step 1: ASR 分片转写
echo "━━━ Step 1/2: ASR 转写（分片，增量落盘）━━━"
echo ""
/usr/local/bin/python3 tools/onnx_asr.py "$VIDEO" \
    --chunk-sec 30 \
    --partial "$TRANSCRIPT" \
    --max-tokens 1024

echo ""
echo "✅ ASR 完成，转写已保存到: $TRANSCRIPT"
echo "   转写字数: $(wc -c < "$TRANSCRIPT") bytes"
echo ""

# Step 2: VL 融合（复用转写，跳过 ASR）
echo "━━━ Step 2/2: VL 融合理解（复用转写）━━━"
echo ""
/usr/local/bin/python3 tools/onnx_video_understand.py \
    --video "$VIDEO" \
    --transcript-file "$TRANSCRIPT" \
    --num-frames 4 \
    --max-tokens 200 \
    --mode video \
    --output "$OUTPUT" \
    "$@"

echo ""
echo "=========================================="
echo " ✅ 全部完成"
echo " 转写文件: $TRANSCRIPT"
echo " 结果文件: $OUTPUT"
echo "=========================================="
