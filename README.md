# VA Video Understand — 本地音视频融合理解（OpenVINO™）

> **运行环境：Skill 中涉及的 AI 模型全部支持纯本地运行（Localhost）**
> **推理框架：OpenVINO™ 及其生态工具（optimum-intel / openvino-genai），充分释放 GPU、NPU 潜力**
> **参考标准：[openvino-dev-samples/local-ai-skill-authoring](https://github.com/openvino-dev-samples/local-ai-skill-authoring)**

[中文](#中文版) | [English](#english)

---

## 中文版

### 这是什么

在**本机**上把一段视频"既看画面、又听语音"地理解出来。全程本地推理，
**不调用任何云端 API**，视频与音频数据不出本机。

1. **ASR**（OpenVINO whisper）— 抽音频，分片转写成文字
2. **VL**（OpenVINO GenAI `VLMPipeline`）— 理解画面
3. **合并** — 把 ASR 转写并入 VL 提示词，输出综合了"看到的"和"听到的"的理解结果

### 为什么需要它：云端 AI 的三个痛点

| 痛点 | 云端方案 | 本 skill |
|---|---|---|
| 大视频传不上 | 需上传，大小/时长常受限 | 本地处理，**无需上传** |
| 长视频被截断 | 超时或静默截断 | 音频按 ≤30s **分片转写，不截断** |
| 隐私不能出网 | 数据出网 | **全程本机，零外发** |

### 运行环境

- **AI 模型全部纯本地运行（Localhost）** —— 无任何云端推理依赖
- **推理框架 OpenVINO™ 2026.3.1**（`optimum-intel` / `openvino-genai`）
- **设备**：GPU > NPU > CPU 自动探测，Intel® Core™ Ultra 等 AI PC 上优先用 GPU/NPU
- **系统**：Ubuntu 20.04+ / Windows 11；Python 3.11；需要 `ffmpeg` + `ffprobe`

### 安装

```bash
# 方式 1：作为 CodeBuddy / Claude skill 安装
npx skills add https://github.com/jianbingz/video_read_onnx_skill.git --agent codebuddy -y

# 方式 2：克隆后手动用
git clone https://github.com/jianbingz/video_read_onnx_skill.git
```

首次运行 `run.sh` 会自动：建 venv（uv）→ 装依赖 → 下载 OpenVINO IR 模型。
模型约 1.6 GB（VL 866 MB + ASR 748 MB），支持断点续传。

### 快速开始

```bash
bash scripts/run.sh 视频.mp4                              # 画面 + 语音 融合理解
bash scripts/run.sh 长视频.mp4 --num-frames 8 --output result.txt
bash scripts/run.sh 视频.mp4 --no-asr                     # 只要画面理解
bash scripts/run.sh 视频.mp4 --device GPU                 # 指定 GPU 推理
bash scripts/run.sh --continue                            # 模型下载续传
bash scripts/check_env.sh                                 # 环境自检
```

输出分两段：`【语音转写】` + `【画面理解】`。

### 测试

```bash
bash test/test.sh          # 全部用例
bash test/test.sh T1       # 只跑 T1
```

17 项断言全部通过（本机 CPU）。样本 `test/storybook_final.mp4`（25 s，864×864，含音轨）。
产物落在 `test/result_full.txt` 与 `test/result_noasr.txt`。详见 [test/README.md](test/README.md)。

实测效果（25 s 童话短片）：转写出"小狐狸露露望着月亮出神…"，
画面理解描述了戴红围巾的橙色小狐狸、穿蓝背带裤的小白兔、发光蘑菇，并读出屏幕上的故事文字。

### 本机实测性能（CPU-only）

> 本机无 GPU / 无 NPU（无 `/dev/dri`、无 `/dev/accel`），以下为 **CPU 实测**，是性能下限。
> GPU/NPU 路径代码完整但**未经本机实测**，需在 Intel AI PC 上验证。

| 环节 | 配置 | 实测 |
|---|---|---|
| VL 模型加载 | Qwen3.5-0.8B-int4-ov, CPU | **3.1 s** |
| VL 生成 | 4 帧, 120 tokens | **44.1 s** |
| ASR 转写 | whisper-medium-int8-ov, 8 s 音频 | ~97 s |
| ASR 转写 | whisper-tiny-int4-ov, 8 s 音频 | **0.4 s** |

**VL 质量实测**（8 s 短剧片段，4 帧）：正确读出画面字幕（"姐姐别划走"、
"老婆在评论区盯着我"），按片段结构化描述人物表情与动作。

### OpenVINO 加速潜力

本机仅 CPU，上表即下限。在 Intel® Core™ Ultra（CPU + GPU + NPU）上应显著更快：

1. **GPU 卸载**：`--device GPU` 把 vision encoder 与 LLM decode 放到集成 GPU
2. **NPU 低功耗**：`--device NPU` 适合长时间转写，功耗远低于 CPU
3. **INT4/INT8 预量化 IR**：模型已是 OpenVINO IR 低位宽格式，GPU/NPU 可直接吃下量化加速

⚠️ 上述为**基于架构的预期**，非本机实测数据。

### 目录结构

```
va-video-understand/
├── SKILL.md              # 技能定义（宿主按 frontmatter 路由）
├── README.md             # 本文件
├── info.json             # 运行时配置（venv / 内存 / 模型清单）
├── meta.json             # 商店元数据
├── requirements.txt      # openvino / optimum-intel / openvino-genai / modelscope
└── scripts/
    ├── run.sh            # 固定入口：硬件检测 → 装环境 → 起 client
    ├── install-env.sh    # uv 建 venv + 装依赖
    ├── client.py         # 短生命周期 client
    ├── server.py         # 常驻进程，模型在内存
    ├── ov_engine.py      # OpenVINO 推理引擎
    ├── model_download.py # .partial 下载 + 校验 + 原子改名
    ├── device.py         # 设备选择 GPU > NPU > CPU
    └── paths.py          # 持久化基础目录
```

### 已知限制

- ONNX INT4 权重（如 `Qwen3.5-0.8B-ONNX` q4）含微软自定义算子
  `com.microsoft.GatherBlockQuantized`，OpenVINO **无法转换**，故直接用官方 OpenVINO IR
- `Qwen3-ASR-0.6B-fp16-ov` 为 Qwen3-Omni 的 `thinker/` 布局，与
  `OVModelForSpeechSeq2Seq` 不匹配，暂未启用
- 长音频必须分片：Whisper 特征处理器单次只处理 30 s 且不报错

---

## English

### What this is

Understand a video — *both seeing the frames and hearing the speech* — **entirely on your
machine**. No cloud API is ever called; video and audio never leave localhost.

1. **ASR** (OpenVINO whisper) — extract audio, chunk it, transcribe to text
2. **VL** (OpenVINO GenAI `VLMPipeline`) — understand the visuals
3. **Merge** — feed the transcript into the VL prompt for a combined understanding

### Why: three pain points of cloud AI

| Pain point | Cloud APIs | This skill |
|---|---|---|
| Large videos can't be uploaded | Must upload, size/duration limits | Runs locally, **no upload** |
| Long videos get truncated | Timeouts / silent truncation | **Chunked transcription (≤30s), no truncation** |
| Privacy can't leave the machine | Data egresses | **Fully local, zero egress** |

### Runtime environment

- **All AI models run purely locally (Localhost)** — no cloud inference dependency
- **Inference framework: OpenVINO™ 2026.3.1** (`optimum-intel` / `openvino-genai`)
- **Device**: GPU > NPU > CPU auto-detect; prefers GPU/NPU on Intel® Core™ Ultra AI PCs
- **System**: Ubuntu 20.04+ / Windows 11; Python 3.11; requires `ffmpeg` + `ffprobe`

### Install

```bash
# Option 1: install as a CodeBuddy / Claude skill
npx skills add https://github.com/jianbingz/video_read_onnx_skill.git --agent codebuddy -y

# Option 2: clone and use manually
git clone https://github.com/jianbingz/video_read_onnx_skill.git
```

The first `run.sh` automatically: creates a venv (uv) → installs deps → downloads the
OpenVINO IR models (~1.6 GB, resumable).

### Quick start

```bash
bash scripts/run.sh video.mp4                              # frames + speech, merged
bash scripts/run.sh long_video.mp4 --num-frames 8 --output result.txt
bash scripts/run.sh video.mp4 --no-asr                     # visual understanding only
bash scripts/run.sh video.mp4 --device GPU                 # force GPU
bash scripts/run.sh --continue                             # resume model download
bash scripts/check_env.sh                                  # env self-check
```

Output has two sections: `【语音转写】` (transcript) and `【画面理解】` (visual understanding).

### Tests

```bash
bash test/test.sh          # all cases
bash test/test.sh T1       # T1 only
```

All 17 assertions pass (CPU, this machine). Sample: `test/storybook_final.mp4`
(25 s, 864×864, with audio). Artifacts land in `test/result_full.txt` and
`test/result_noasr.txt`. See [test/README.md](test/README.md).

Measured result (25 s fairy-tale clip): transcribed "小狐狸露露望着月亮出神…", and the visual
understanding described an orange fox with a red scarf, a white rabbit in blue overalls,
glowing mushrooms — and read the story text on screen.

### Measured performance (CPU-only)

> This machine has **no GPU / no NPU** (no `/dev/dri`, no `/dev/accel`), so the numbers below
> are **CPU measurements — the performance floor**.
> The GPU/NPU code path is complete but **unverified here**; it needs an Intel AI PC to validate.

| Stage | Config | Measured |
|---|---|---|
| VL model load | Qwen3.5-0.8B-int4-ov, CPU | **3.1 s** |
| VL generation | 4 frames, 120 tokens | **44.1 s** |
| ASR transcribe | whisper-medium-int8-ov, 8 s audio | ~97 s |
| ASR transcribe | whisper-tiny-int4-ov, 8 s audio | **0.4 s** |

**VL quality** (8 s drama clip, 4 frames): correctly reads on-screen subtitles
("姐姐别划走", "老婆在评论区盯着我") and describes characters' expressions segment by segment.

### OpenVINO acceleration potential

The table above is the floor (CPU only). On Intel® Core™ Ultra (CPU + GPU + NPU) it should be
significantly faster:

1. **GPU offload**: `--device GPU` moves the vision encoder and LLM decode to the integrated GPU
2. **Low-power NPU**: `--device NPU` suits long transcription runs at far lower power than CPU
3. **INT4/INT8 pre-quantized IR**: models ship as low-bit-width OpenVINO IR, so GPU/NPU can
   consume the quantization directly with no runtime conversion

⚠️ The above is an **architecture-based expectation, not measured data** — this machine has
no GPU/NPU.

### Project layout

```
va-video-understand/
├── SKILL.md              # Skill definition (host routes on frontmatter)
├── README.md             # This file
├── info.json             # Runtime config (venv / memory / model manifest)
├── meta.json             # Store metadata
├── requirements.txt      # openvino / optimum-intel / openvino-genai / modelscope
└── scripts/
    ├── run.sh            # FIXED entry: hw detect → install env → launch client
    ├── install-env.sh    # uv venv + deps
    ├── client.py         # Short-lived client
    ├── server.py         # Long-lived process, model resident
    ├── ov_engine.py      # OpenVINO inference engine
    ├── model_download.py # .partial download + validate + atomic rename
    ├── device.py         # Device selection GPU > NPU > CPU
    └── paths.py          # Persistent base directory
```

### Known limitations

- ONNX INT4 weights (e.g. `Qwen3.5-0.8B-ONNX` q4) use the Microsoft custom op
  `com.microsoft.GatherBlockQuantized`, which OpenVINO **cannot convert** — hence this skill
  uses the official OpenVINO IR directly
- `Qwen3-ASR-0.6B-fp16-ov` uses Qwen3-Omni's `thinker/` layout, incompatible with
  `OVModelForSpeechSeq2Seq`; not enabled yet
- Long audio must be chunked: the Whisper feature processor silently handles only 30 s

---

## 仓库 / Repository

- GitHub: https://github.com/jianbingz/video_read_onnx_skill
- CNB (private mirror): https://cnb.cool/hzwxkf/ms_va_read
