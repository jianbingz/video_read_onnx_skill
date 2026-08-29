#!/usr/bin/env bash
# run.sh — 一键运行主流程（ASR + VL 融合理解）
# 用法:
#   bash scripts/run.sh <视频路径> [选项]
#
# 示例:
#   bash scripts/run.sh 参考素材/xxx.mp4
#   bash scripts/run.sh 参考素材/xxx.mp4 --num-frames 8 --max-tokens 300
#   bash scripts/run.sh 长视频.mp4 --asr-partial /tmp/t.txt
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "用法: bash scripts/run.sh <视频路径> [透传给 onnx_video_understand.py 的参数]"
    echo ""
    echo "示例:"
    echo "  bash scripts/run.sh 参考素材/xxx.mp4"
    echo "  bash scripts/run.sh 参考素材/xxx.mp4 --num-frames 8 --max-tokens 300"
    echo "  bash scripts/run.sh 长视频.mp4 --asr-partial /tmp/transcript.txt"
    exit 1
fi

VIDEO="$1"
shift

# 定位仓库根目录
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# 检查视频存在
if [ ! -f "$VIDEO" ]; then
    echo "❌ 视频文件不存在: $VIDEO"
    exit 1
fi

# 自动判断时长，长视频自动加 --asr-partial
DURATION=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$VIDEO" 2>/dev/null || echo "0")
DURATION_INT=${DURATION%.*}

if [ "${DURATION_INT:-0}" -gt 30 ]; then
    PARTIAL="/tmp/va_transcript_$(basename "$VIDEO" .mp4).txt"
    echo "⏱  视频 ${DURATION}s (>30s)，自动启用 --asr-partial $PARTIAL"
    echo ""
    set -- --asr-partial "$PARTIAL" "$@"
fi

# 默认输出
OUTPUT="/tmp/va_result_$(basename "$VIDEO" .mp4).txt"
HAS_OUTPUT=false
for arg in "$@"; do
    if [ "$arg" = "--output" ]; then
        HAS_OUTPUT=true
    fi
done
if [ "$HAS_OUTPUT" = false ]; then
    set -- --output "$OUTPUT" "$@"
fi

echo "🎬 运行: onnx_video_understand.py --video $VIDEO $*"
echo ""

cd "$REPO_ROOT"
/usr/local/bin/python3 tools/onnx_video_understand.py --video "$VIDEO" "$@"

echo ""
echo "✅ 完成。结果已保存到: $OUTPUT"
