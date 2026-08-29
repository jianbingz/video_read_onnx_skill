# VA Video Understand (音视频融合理解 · ONNX)

> CPU-only 本地音视频理解技能：ASR 转写 + 视觉理解 + 合并推理，基于 ONNX Runtime。
> CPU-only local video+audio understanding: ASR transcription + vision understanding + merged reasoning, on ONNX Runtime.

---

## 中文版

### 这是什么

在 **CPU-only** 环境下，把一段视频"既看画面、又听语音"地理解出来。全程本地推理，不依赖 GPU、不依赖云端 API。

1. **ASR**（Qwen3-ASR-0.6B）：抽音频转写成文字
2. **VL**（Qwen3.5-0.8B 默认 / 可选 Qwen3-VL 2B/4B）：理解画面
3. **合并**：把 ASR 转写塞进 VL 的 prompt，让模型综合"看到的"和"听到的"输出总结

**解决云端 AI 的痛点**：传不上/不接受大视频、超长视频被截断、隐私不能出网。

### 运行环境

- **Ubuntu 20.04+**（Linux x86_64），CPU-only，无需 GPU
- Python 3.11+（推荐用 [uv](https://github.com/astral-sh/uv) 管理，也可系统 python3 + pip）
- 系统组件：`ffmpeg` + `ffprobe`（`sudo apt-get install -y ffmpeg`）
- Python 依赖见 `requirements.txt`

### 安装

```bash
# 方式 1：作为 CodeBuddy 技能安装（推荐）
npx skills add https://github.com/jianbingz/video_read_onnx_skill.git --agent codebuddy -y

# 方式 2：克隆仓库手动用
git clone https://github.com/jianbingz/video_read_onnx_skill.git
cd video_read_onnx_skill
```

安装 Python 依赖（任选其一）：

```bash
uv pip install -r requirements.txt          # 有 uv
python3 -m pip install -r requirements.txt   # 无 uv
```

**模型权重需单独下载**（gitignore，不入库），用 `ms` 命令（ms-hub）：

```bash
ms download onnx-community/Qwen3.5-0.8B-ONNX -o models/qwen3.5-0.8b-onnx
ms download baicai1145/Qwen3-ASR-0.6B-ONNX  -o models/qwen3-asr-0.6b-onnx
# 可选：ms download onnx-community/Qwen3-VL-4B-Instruct-ONNX -o models/qwen3-vl-4b-onnx
```

> 最少需要 `qwen3.5-0.8b-onnx` + `qwen3-asr-0.6b-onnx` 两个目录。

### 快速开始

```bash
# 一键运行主流程（自动判断长视频，加增量落盘）
bash scripts/run.sh 你的视频.mp4

# 长视频分步：先转写落盘，再融合
bash scripts/long_video.sh 长视频.mp4

# 环境自检
bash scripts/check_env.sh

# 安装/检查依赖
bash scripts/install.sh
```

### 配套脚本

| 脚本 | 用途 |
|------|------|
| `scripts/check_env.sh` | 环境自检（python/依赖/ffmpeg/模型） |
| `scripts/install.sh` | 安装依赖 + 检查模型下载 |
| `scripts/run.sh` | 一键运行主流程（长视频自动 `--asr-partial`） |
| `scripts/long_video.sh` | 长视频分步（ASR 落盘 → VL 融合） |

### 长视频处理

长音频会被自动分片（每片 ≤30s）避免静默截断。长视频建议：

1. `bash scripts/long_video.sh 视频.mp4` —— 自动先转写落盘，再融合
2. 或直接用 `--asr-partial` 增量落盘，中断可续

### 目录结构

```
va-video-understand/
├── SKILL.md            # 技能定义（详细用法/坑点/架构）
├── README.md           # 本文件
├── requirements.txt    # Python 依赖
└── scripts/            # 配套脚本
    ├── check_env.sh
    ├── install.sh
    ├── run.sh
    └── long_video.sh
```

---

## English

### What is this

Understand a video "both seeing the frames and hearing the speech" entirely on **CPU-only**, locally — no GPU, no cloud API.

1. **ASR** (Qwen3-ASR-0.6B): extract audio and transcribe to text
2. **VL** (Qwen3.5-0.8B default / optional Qwen3-VL 2B/4B): understand the visuals
3. **Merge**: feed the ASR transcript into the VL prompt so the model reasons over both what is seen and what is said

**Solves cloud-AI pain points**: can't upload/accept large videos, long videos get truncated, privacy can't leave the machine.

### Environment

- **Ubuntu 20.04+** (Linux x86_64), CPU-only, no GPU required
- Python 3.11+ (use [uv](https://github.com/astral-sh/uv) if available; system python3 + pip otherwise)
- System packages: `ffmpeg` + `ffprobe` (`sudo apt-get install -y ffmpeg`)
- Python deps in `requirements.txt`

### Install

```bash
# Option 1: install as a CodeBuddy skill (recommended)
npx skills add https://github.com/jianbingz/video_read_onnx_skill.git --agent codebuddy -y

# Option 2: clone and use manually
git clone https://github.com/jianbingz/video_read_onnx_skill.git
cd video_read_onnx_skill
```

Install Python dependencies (either):

```bash
uv pip install -r requirements.txt          # if uv is available
python3 -m pip install -r requirements.txt   # otherwise
```

**Model weights must be downloaded separately** (gitignored, not in repo), via the `ms` command (ms-hub):

```bash
ms download onnx-community/Qwen3.5-0.8B-ONNX -o models/qwen3.5-0.8b-onnx
ms download baicai1145/Qwen3-ASR-0.6B-ONNX  -o models/qwen3-asr-0.6b-onnx
# optional: ms download onnx-community/Qwen3-VL-4B-Instruct-ONNX -o models/qwen3-vl-4b-onnx
```

> At minimum you need `qwen3.5-0.8b-onnx` + `qwen3-asr-0.6b-onnx`.

### Quick start

```bash
# One-shot main pipeline (auto-detect long video, adds incremental save)
bash scripts/run.sh your_video.mp4

# Long video in two steps: transcribe first, then merge
bash scripts/long_video.sh long_video.mp4

# Env self-check
bash scripts/check_env.sh

# Install / check dependencies
bash scripts/install.sh
```

### Bundled scripts

| Script | Purpose |
|--------|---------|
| `scripts/check_env.sh` | Env self-check (python/deps/ffmpeg/models) |
| `scripts/install.sh` | Install deps + check model download |
| `scripts/run.sh` | One-shot main pipeline (auto `--asr-partial` for long video) |
| `scripts/long_video.sh` | Long video in two steps (ASR save → VL merge) |

### Long video handling

Long audio is auto-chunked (≤30s each) to avoid silent truncation. For long videos:

1. `bash scripts/long_video.sh video.mp4` — auto transcribes to disk first, then merges
2. Or pass `--asr-partial` for incremental save; resumable on interruption

### Project layout

```
va-video-understand/
├── SKILL.md            # Skill definition (detailed usage / pitfalls / architecture)
├── README.md           # This file
├── requirements.txt    # Python dependencies
└── scripts/            # Bundled scripts
    ├── check_env.sh
    ├── install.sh
    ├── run.sh
    └── long_video.sh
```

---

## 仓库 / Repository

- GitHub: https://github.com/jianbingz/video_read_onnx_skill
- CNB (private mirror): https://cnb.cool/hzwxkf/ms_va_read
