# 测试用例说明 / Test Cases

## 样本 / Sample

| 项目 | 值 |
|------|-----|
| 文件 | `test/storybook_final.mp4` |
| 时长 | 25.0 s |
| 分辨率 | 864 × 864 |
| 音轨 | 有（用于 ASR） |
| 大小 | 4.8 MB |

选这个样本的原因：25 s 恰好在单个 30 s 分片内，能同时验证
「ASR 分片逻辑的单片路径」和「VL 抽帧理解」，且体积小、跑得快。
（超过 30 s 的视频会走多分片路径，逻辑见 `ov_engine.chunk_audio()`。）

## 运行 / Run

```bash
cd /mnt/workspace/.codebuddy/skills/va-video-understand
bash test/test.sh          # 跑全部用例
bash test/test.sh T1       # 只跑 T1
```

预估耗时：首次约 3–5 分钟（含模型加载），服务常驻后约 1–2 分钟。

## 用例 / Cases

| 用例 | 验证内容 | 期望 |
|------|---------|------|
| **T1** 完整流程 | ASR 转写 + VL 融合全链路 | 退出码 0；输出含 `【语音转写】` 与 `【画面理解】` 两段；两段内容均非空 |
| **T2** 仅画面 | `--no-asr` 跳过语音 | 退出码 0；只有 `【画面理解】`，无转写内容 |
| **T3** 参数校验 | 错误输入的处理 | 缺视频路径 → 退出码 **1**；文件不存在 → 退出码 **1** |
| **T4** 服务状态 | 常驻 server 的 status 协议 | Unix socket 存在；`{"op":"status"}` 返回 `state=running` |
| **T5** 产物落盘 | 结果文件与日志 | `result_full.txt` / `result_noasr.txt` 存在且非空；日志写入 `$OPENVINO_BASE_DIR/log/` |

退出码约定（对齐 `local-ai-skill-authoring` 的 best-practices）：

| 码 | 含义 |
|----|------|
| 0 | 成功 |
| 1 | 一般错误（参数错误 / 硬件不支持 / 缺依赖） |
| 2 | 连接 / 通信错误 |
| 3 | 模型下载中，需 `--continue` |

## 产物 / Artifacts

测试运行后 `test/` 目录下会生成：

| 文件 | 说明 |
|------|------|
| `result_full.txt` | T1 产物：完整融合理解结果（转写 + 画面理解） |
| `result_noasr.txt` | T2 产物：仅画面理解结果 |
| `t1_stdout.log` | T1 的完整 stdout（含模型加载、耗时等） |
| `t2_stdout.log` | T2 的完整 stdout |
| `t3_stdout.log` / `t3b_stdout.log` | T3 参数校验输出 |
| `storybook_final.mp4` | 测试样本（输入） |

## 测试环境 / Environment

| 项目 | 值 |
|------|-----|
| OS | Ubuntu 20.04+ (Linux x86_64) |
| OpenVINO | 2026.3.1 |
| 设备 | **CPU**（本机无 `/dev/dri`、无 `/dev/accel`） |
| VL 模型 | `OpenVINO/Qwen3.5-0.8B-int4-ov` (INT4) |
| ASR 模型 | `OpenVINO/whisper-medium-int8-ov` (INT8) |

> ⚠️ 本机无 GPU / NPU，以上用例只在 **CPU 路径**上验证过。
> GPU / NPU 路径代码完整（`scripts/device.py` 做设备选择），但需在 Intel AI PC 上补测。

## 未覆盖 / Not covered

- **模型首次下载 + `--continue` 断点续传**：需清空 `$OPENVINO_BASE_DIR/models/` 后重跑，
  且要人为中断才能触发退出码 3 与续传路径
- **GPU / NPU 执行**：本机无相关硬件
- **超长视频多分片**：样本只有 25 s；34 分钟级视频的实测数据见主 README 的对比记录
