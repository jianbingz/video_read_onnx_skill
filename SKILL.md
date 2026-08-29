---
name: va-video-understand
description: CPU-only 本地音视频融合理解技能（ASR 转写 + 视觉理解 + 合并推理），基于 ONNX Runtime 的 Qwen3.5-0.8B / Qwen3-VL 模型。凡是涉及"理解视频内容"、"看懂视频里说了什么 + 演了什么"、"本地/离线视频理解"、"长视频转写后做视觉总结"、"云端 AI 不接受大视频"、"视频总结/剧情梳理/字幕识别"、"ASR + 视觉融合"等需求，都应优先使用本技能，即使用户没有明说"用 ONNX"或"本地推理"。
---

# VA Video Understanding（音视频融合理解，本地 ONNX）

把一段视频"既看画面、又听语音"地理解出来：

1. **ASR**（`Qwen3-ASR-0.6B`）：抽出音频转写成文字。
2. **VL**（`Qwen3.5-0.8B`，默认；或 `Qwen3-VL 2B/4B`）：理解画面。
3. **合并**：把 ASR 转写塞进 VL 的 prompt，让模型综合"看到的"和"听到的"输出总结。

全部在本地 CPU 上跑（ONNX Runtime），**不依赖 GPU、不依赖云端 API**。这正好解决云端 AI 常见的痛点：**传不上/不接受大视频、超长视频被截断、隐私不能出网**。

> 本技能的核心入口是 `onnx_video_understand.py`（主流程）。它默认用 **Qwen3.5-0.8B + 不抽帧（`--mode video`）**，这是实测三档模型 × 两种模式里**最快且质量最好**的组合（8s 视频约 20~43s）。

---

## 0. 配套脚本（优先使用）

本技能自带 `scripts/` 目录，**优先调脚本而不是自己拼 python 命令**：

| 脚本 | 用途 | 用法 |
|------|------|------|
| `scripts/check_env.sh` | 环境自检（python/依赖/ffmpeg/模型） | `bash scripts/check_env.sh` |
| `scripts/install.sh` | 安装依赖 + 检查模型下载 | `bash scripts/install.sh` |
| `scripts/run.sh` | 一键运行主流程（自动判断长视频加 `--asr-partial`） | `bash scripts/run.sh <视频> [参数]` |
| `scripts/long_video.sh` | 长视频分步（先 ASR 落盘 → 再 VL 融合） | `bash scripts/long_video.sh <视频> [参数]` |

> 脚本会自动定位仓库根目录、检查视频存在、长视频自动加增量落盘参数。
> 如果脚本不可用（权限/路径问题），再回退到手动拼 python 命令（见 §2/§4）。

## 0. 仓库与环境

- **运行环境**：Ubuntu 20.04+（Linux x86_64），CPU-only，无需 GPU。
- 仓库根目录：`/mnt/workspace/va_read/video_audio_read`
- 所有命令都在该目录下执行：`cd /mnt/workspace/va_read/video_audio_read`
- **Python 3.11+**：本环境用 `/usr/local/bin/python3`（3.11.x）。如果用户环境有 `uv`，优先用 `uv` 管理 Python 和依赖；没有 uv 就用系统 python3 + pip。
- **系统组件**：`ffmpeg` + `ffprobe`（抽帧、抽音频）。Ubuntu 安装：`sudo apt-get install -y ffmpeg`。
- **Python 依赖**（见 `requirements.txt`，AI 可自动安装）：
  `onnxruntime`、`transformers`、`tokenizers`、`numpy`、`Pillow`、`soundfile`
  安装方式（任选）：
  ```bash
  # 方式 A: uv（推荐，自动管理 venv）
  uv pip install -r requirements.txt
  # 方式 B: 系统 pip
  python3 -m pip install -r requirements.txt
  ```
- 代码在 `tools/`，是独立 CLI 脚本（无 build / linter / 测试框架）。
- 模型权重在 `models/`（gitignored，不入库）。
- ⚠️ `tools/up.sh` **当前不可用**（依赖不存在的脚本），不要用它，直接跑 python 入口。

---

## 1. 安装 / 下载（第一次使用必看）

模型权重在 `models/`（被 `.gitignore` 排除，不入库）。**跑任何东西之前，必须先确认 `models/` 下有三个模型目录都在**：

```bash
cd /mnt/workspace/va_read/video_audio_read
ls models/
# 期望看到：qwen3.5-0.8b-onnx  qwen3-asr-0.6b-onnx  qwen3-vl-2b-onnx  qwen3-vl-4b-onnx
```

如果缺，用 `ms` 命令（ms-hub skill）下载到 `models/`：

| 模型 | 来源 | 本地路径 | 用途 |
|------|------|----------|------|
| Qwen3.5-0.8B ONNX (q4, ~700MB) | `onnx-community/Qwen3.5-0.8B-ONNX` | `models/qwen3.5-0.8b-onnx/` | **默认 VL 模型**（最快最稳） |
| Qwen3-ASR-0.6B ONNX | `baicai1145/Qwen3-ASR-0.6B-ONNX` | `models/qwen3-asr-0.6b-onnx/` | ASR 转写 |
| Qwen3-VL-4B ONNX (CPU INT4) | `onnx-community/Qwen3-VL-4B-Instruct-ONNX` | `models/qwen3-vl-4b-onnx/onnxruntime/cpu_and_mobile/cpu-int4-rtn-block-32/` | 可选 VL（质量更好但长 prompt 易啰嗦/提前 EOS） |
| Qwen3-VL-2B ONNX (CPU INT4) | `onnx-community/Qwen3-VL-2B-Instruct-ONNX` | `models/qwen3-vl-2b-onnx/...` | 可选 VL（比 4B 快，质量略降） |

> 只用默认组合的话，**至少需要** `qwen3.5-0.8b-onnx` 和 `qwen3-asr-0.6b-onnx` 两个目录。
> VL 的 4B/2B 只下载 `cpu-int4-rtn-block-32` 子目录即可（INT4 量化，CPU 推理用）。
> 模型目录内包含 `vision.onnx` / `embedding.onnx` / `text.onnx`（0.8B 为 `embed_tokens.onnx`）+ `config.json` / `tokenizer.json`。

依赖安装（一般已装，缺则补）：

```bash
/usr/local/bin/python3 -m pip install onnxruntime transformers tokenizers numpy Pillow soundfile
ffmpeg -version && ffprobe -version   # 确认存在
```

---

## 2. 主流程：ASR + 视觉融合理解

**这是本技能的核心命令**——音频转写和画面理解一起做，输出分两段：`【语音转写】` + `【画面理解】`。ASR 文本会自动并入 VL prompt，所以模型能同时利用"听到的台词"和"看到的画面"（实测 0.8B 会直接引用转写里的台词并结合画面总结）。

```bash
cd /mnt/workspace/va_read/video_audio_read

# 默认：Qwen3.5-0.8B + 不抽帧(--mode video) + ASR（最快，8s 视频约 43s）
/usr/local/bin/python3 tools/onnx_video_understand.py \
    --video "参考素材/你的视频.mp4" \
    --num-frames 4 --max-tokens 200 --asr-max-tokens 1024 \
    --output result.txt
```

### 参数说明

| 参数 | 含义 | 建议 |
|------|------|------|
| `--video` | 视频路径（mp4 等），也可传音频文件 | 必填 |
| `--num-frames` | 抽给 VL 的帧数 | **4~8**，越多 prefill 越慢 |
| `--mode` | `video`=不抽帧原生时序（**默认，推荐**）/ `frames`=逐帧独立 | 短视频/动作理解用 `video`；单帧问答用 `frames` |
| `--model` | `0.8b`(Qwen3.5, 默认/最快最稳) / `2b` / `4b`(Qwen3-VL) / 或目录路径 | 默认 `0.8b` |
| `--max-tokens` | VL 输出 token 上限 | 200 左右够总结 |
| `--asr-max-tokens` | ASR 输出 token 上限 | 1024 |
| `--asr-chunk-sec` | 长音频分片长度（秒，**默认 30**，特征处理器单次上限） | 长音频见 §4 |
| `--asr-partial` | 长音频每转完一片就追加写入该文件（**中断不丢**） | 长视频必开 |
| `--transcript-file` | 直接读已保存的 ASR 转写文件，**跳过 ASR 只跑 VL** | 长视频分段转写后复用 |
| `--no-asr` | 跳过语音只做画面理解 | 无音频/只想要画面时 |
| `--prompt` | VL 提示词；留空则按是否启用 ASR 自动选默认措辞 | 按需 |
| `--output` | 结果写到文件 | 建议指定，便于后续处理 |

---

## 3. 实际测试方法（怎么验证跑得通）

"跑一个测试" = 对一个样本视频跑入口脚本，看输出是否合理。

### 3.1 快速冒烟测试（确认环境 OK）

```bash
cd /mnt/workspace/va_read/video_audio_read
# 用一个短视频，看能否出【语音转写】+【画面理解】两段
/usr/local/bin/python3 tools/onnx_video_understand.py \
    --video "参考素材/后续剧情_#离职当天系统崩了_xWT111.mp4" \
    --num-frames 4 --max-tokens 200 --asr-max-tokens 1024
```

正常输出应包含：
- `【语音转写】`：ASR 转出的台词文本。
- `【画面理解】`：结合画面的描述/总结，且会引用转写中的内容。

### 3.2 分模块测试（定位问题）

- **只测 ASR**（确认转写对不对、有没有被截断）：
  ```bash
  /usr/local/bin/python3 tools/onnx_asr.py 参考素材/xxx.mp4 --max-tokens 1024
  # 也支持直接传 .wav：tools/onnx_asr.py audio.wav
  ```
- **只测视觉（不抽帧）**：
  ```bash
  /usr/local/bin/python3 tools/qwen35_vl.py \
      --video 参考素材/xxx.mp4 --num-frames 4 --mode video \
      --prompt "描述这个视频的内容"
  ```
- **单图/多图视觉**：
  ```bash
  /usr/local/bin/python3 tools/onnx_vl.py --images a.jpg b.jpg --prompt "这几张图有什么关系"
  ```
- **换模型/模式对比**（确认 0.8b+video 确实是最优）：
  ```bash
  /usr/local/bin/python3 tools/onnx_video_understand.py --video xxx.mp4 --model 4b --mode frames
  ```

### 3.3 质量/性能参考（CPU，仅供对照）

- 0.8B 不抽帧 + ASR：8s 视频约 **42.8s**（最快最稳）。
- 2B 不抽帧（无 ASR）：约 31.7s。
- 4B 抽帧 2 帧：约 57.2s。
- 抽帧越多 prefill 越慢，`--num-frames` 控制在 4~8。
- 加载 `text.onnx` 时打印 `Error merging shape info ... Falling back to lenient merge` 是**非致命**的，模型正常，别当报错。

---

## 4. 大文件 / 长视频处理（解决云端痛点的关键）

云端 AI 的典型痛点：**视频太大传不上去、超过时长被截断、隐私不能出网**。本技能全程本地，天然规避；但长视频还要注意下面几点。

### 4.1 长音频自动分片（>30s 必须走这条路）

`WhisperFeatureExtractor` **单次只处理前 30s 且不报错**（静默截断）。所以长音频必须走 `onnx_asr.asr_transcribe_long()`（`onnx_video_understand.py` 和 `onnx_asr.py` 的 CLI 入口都已自动分片，按 `--asr-chunk-sec` 切，默认 30s）。

**长视频务必加 `--asr-partial`**：每转完一片就追加写入文件，中途被杀/断电也不丢已转写的内容。

```bash
/usr/local/bin/python3 tools/onnx_video_understand.py \
    --video "很长的视频.mp4" \
    --num-frames 8 --max-tokens 300 --asr-max-tokens 1024 \
    --asr-chunk-sec 30 \
    --asr-partial /tmp/transcript_long.txt \
    --output /tmp/result_long.txt
```

### 4.2 超长视频：分两步走（先转写，再融合）

对非常长的视频（几十分钟以上），建议把 ASR 和 VL 拆开，避免一次性跑太久：

1. **先只跑 ASR，把转写落盘**：
   ```bash
   /usr/local/bin/python3 tools/onnx_asr.py 超长视频.mp4 \
       --chunk-sec 30 --partial /tmp/transcript.txt --max-tokens 1024
   ```
2. **再用转写文件跑 VL（跳过 ASR）**：
   ```bash
   /usr/local/bin/python3 tools/onnx_video_understand.py \
       --video 超长视频.mp4 \
       --transcript-file /tmp/transcript.txt \
       --num-frames 8 --max-tokens 300 --mode video \
       --output /tmp/result.txt
   ```

`--transcript-file` 会直接读取已保存的 ASR 文本，**不再重跑 ASR**，只跑视觉融合。这对"转写已经很贵、想反复调 VL prompt"的场景特别有用。

### 4.3 抽帧数量要随视频长度调整

- 短视频（≤30s）：`--num-frames 4`。
- 中等（1~10min）：`--num-frames 6~8`，`--mode video`（不抽帧，视觉 token 减半，更快）。
- 很长（>10min）：考虑分段——按时间段切几段，分别跑融合，最后人工/脚本汇总；不要指望单段帧数能覆盖全片。

> 不抽帧（`--mode video`）把 N 帧打包成一个带时间维的块，视觉 token ≈ 抽帧模式的一半，prefill 约快 2x。所以**优先用 `--mode video`**。

### 4.4 输出落盘与增量

- 总是加 `--output <path>`，把结果写到文件，方便后续读取/归档，不依赖终端回显。
- 长音频加 `--asr-partial <path>`，转写增量落盘，中断可续。

---

## 5. 关键坑（改代码前必读，别回退）

1. **长音频不分会被静默截断到 30s**（`WhisperFeatureExtractor` 只取前 30s 且不报错）。一律走 `asr_transcribe_long()` 分片路径，别用单次调用。
2. **ONNX `embedding.onnx` 只认 `image_pad`**，不认 `video_pad`。所以即使 `--mode video`，prompt 里也用 `image_pad` 占位符；帧只是作为一个 `(grid_t,h,w)` 时序块送进去。
3. **`embedding.onnx` 不展开 image token**：`input_ids` 必须已包含恰好 `(h_p//2)*(w_p//2)` 个 `image_pad` 占位符，数量必须与视觉特征数一致，否则 `ValueError`。
4. **`pixel_values` 通道维 = 1536**：单图按 `temporal_patch_size=2` 重复再折叠成 `3*2*16*16=1536`（与 HF `Qwen2VLImageProcessor` 一致）。
5. **mrope `position_ids`** 要复刻 HF `get_rope_index`：图片 token 用 3D `(t,h,w)` 坐标并叠加前置文本长度；图片后文本从 `max(spatial)+offset+1` 继续（不是 +1）。见 `onnx_vl.build_position_ids()`。
6. **VL tokenizer 不能用 `AutoTokenizer`**（`extra_special_tokens` 是 list，transformers 4.55 期望 dict 会报错）。改用 `tokenizers.Tokenizer.from_file("tokenizer.json")` + 整数 token id。（ASR 用 `AutoTokenizer` 没问题。）
7. **greedy 解码会死循环**（如"陆沉（陆沉（陆沉"）。`onnx_vl` 用 `repetition_penalty=1.1`；`onnx_asr` 在最后 24 token ≤3 个不同 token 时跳出。保留这些保护。

### 特殊 token id

- Qwen3-VL (4B/2B): im_start=151644, im_end/eos=151645, pad/bos=151643, vision_start=151652, vision_end=151653, image_pad=151655, video_pad=151656。
- Qwen3.5-0.8B（不同词表）: im_start=248045, im_end=248046, eos=248044, vision_start=248053, vision_end=248054, image_pad=248056, video_pad=248057。

---

## 6. 架构速览（`tools/`）

脚本互相 `import`（`sys.path.insert(0, ...)`），都是独立 CLI。

- **`onnx_video_understand.py`** — 主入口。跑 ASR → 跑 VL → 把转写并入 prompt 合并。按 `--model` 分派到 `qwen35_vl.run_on_images`（0.8b）或 `onnx_vl.vl_generate`（2b/4b）。
- **`onnx_vl.py`**（993 行）— 共享核心模块：`VLConfig`/`configure()`（从 `config.json` 读架构与预处理参数）、`preprocess_image()`/`preprocess_video()`（smart_resize→rescale→normalize→patchify 成 `[num_patches,1536]`）、`build_chat_prompt()`、`build_position_ids()`（mrope 的 numpy 移植）、`extract_frames()`（ffmpeg）、`vl_generate()`。也是 Qwen3-VL-4B/2B 的 CLI。
- **`qwen35_vl.py`** — Qwen3.5-0.8B（混合线性+全注意力，架构不同），复用 `onnx_vl` 的预处理/prompt/mrope，但有自己的 `generate()`（KV 缓存逻辑不兼容），对外暴露 `run_on_images()`。
- **`onnx_asr.py`** — 独立 ASR；`asr_transcribe_long()` 是长音频必须用的函数。

### 两种输入模式（`--mode`）

- `frames`（抽帧）：N 帧 → N 个独立视觉块，token = N×(h/2)×(w/2)，帧间无时序关系。
- `video`（不抽帧，原生时序，**默认推荐**）：N 帧打包成**一个**块 `image_grid_thw=[grid_t,h,w]`，vision 塔做 3D 时序合并，mrope 时间轴拿到真实时间步。token ≈ 抽帧的一半，prefill 约快 2x。

### 模型选型结论

**Qwen3.5-0.8B + `--mode video` 是首选**：最快（8s 约 20.5s）且质量最好（能读画面字幕、描述人物动作）。Qwen3-VL 4B/2B INT4 在长 prompt 下易啰嗦/提前 EOS，0.8B 反而更稳。

---

## 7. 常用命令速查

```bash
cd /mnt/workspace/va_read/video_audio_read

# ① 主流程（默认 0.8b + 不抽帧 + ASR）
python3 tools/onnx_video_understand.py --video 参考素材/xxx.mp4 \
    --num-frames 4 --max-tokens 200 --asr-max-tokens 1024 --output result.txt

# ② 只最快单模型
python3 tools/qwen35_vl.py --video 参考素材/xxx.mp4 --num-frames 4 --mode video --prompt "描述这个视频的内容"

# ③ 只画面（单图/多图/视频帧）
python3 tools/onnx_vl.py --images some.jpg --prompt "描述这张图片"
python3 tools/onnx_vl.py --model 2b --mode video --video 参考素材/xxx.mp4 --num-frames 4 --prompt "..."

# ④ 只 ASR（长音频自动分片）
python3 tools/onnx_asr.py 参考素材/xxx.mp4 --max-tokens 1024

# ⑤ 长视频：先转写落盘，再融合
python3 tools/onnx_asr.py 长视频.mp4 --chunk-sec 30 --partial /tmp/t.txt --max-tokens 1024
python3 tools/onnx_video_understand.py --video 长视频.mp4 --transcript-file /tmp/t.txt \
    --num-frames 8 --max-tokens 300 --mode video --output /tmp/result.txt
```
