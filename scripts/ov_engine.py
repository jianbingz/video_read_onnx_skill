"""ov_engine.py — OpenVINO 原生推理引擎（AI PC 推荐路径）

两段推理全部走 OpenVINO IR（.xml/.bin）：

  VL : OpenVINO GenAI `VLMPipeline`  —— OpenVINO 官方原生多模态推理接口
       模型 OpenVINO/Qwen3.5-0.8B-int4-ov（INT4 OpenVINO IR）
       ✔ 本机 CPU 实测通过：4 帧理解 44.1s，能读画面字幕并按片段结构化描述

  ASR: optimum-intel `OVModelForSpeechSeq2Seq`
       候选（按精度优先 / 速度优先可切）：
         - snake7gun/Qwen3-ASR-0.6B-fp16-ov   (精度优先)
         - OpenVINO/whisper-medium-int8-ov     (中文实测可用)
         - OpenVINO/whisper-tiny-int4-ov       (速度优先, 0.4s/8s音频)

设备选择 GPU > NPU > CPU（device.pick_device）。
本机无 /dev/dri、无 /dev/accel，实测只命中 CPU。
"""
import os
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paths  # noqa: E402


def _cfg(stream) -> None:
    reconfigure = getattr(stream, "reconfigure", None)
    if callable(reconfigure):
        reconfigure(encoding="utf-8")


_cfg(sys.stdout)
_cfg(sys.stderr)

VL_DIR = "Qwen3.5-0.8B-int4-ov"

# ASR 候选，按顺序尝试（第一个可用的胜出）
#
# 注：snake7gun/Qwen3-ASR-0.6B-fp16-ov 虽然已下载，但其布局是 Qwen3-Omni 风格的
# thinker/ 子目录，OVModelForSpeechSeq2Seq 期望顶层 openvino_encoder_model.xml，
# 会误判为"无 OpenVINO 文件"并尝试 export（需 torch 原始权重，会长时间挂起）。
# 故此处不使用，待接入 Qwen3-Omni 专用 pipeline 后再启用。
ASR_CANDIDATES = [
    "whisper-medium-int8-ov",      # 中文实测可用，精度较好
    "whisper-tiny-int4-ov",        # 速度优先（8s 音频 0.4s）
]

# whisper 系走 Seq2Seq；Qwen3-ASR 走 GenAI 的 speech pipeline
WHISPER_DIRS = {"whisper-medium-int8-ov", "whisper-tiny-int4-ov"}


def pick_device(requested: str = "AUTO") -> str:
    import device

    return device.pick_device(requested)


class Engine:
    """持有 OpenVINO 编译后的模型，常驻内存供 server 复用。"""

    def __init__(self, device: str = "AUTO"):
        self.device = pick_device(device)
        self.vl_pipe = None
        self.asr_model = None
        self.asr_processor = None
        self.asr_dir = None
        self.load_log: list = []

    # ---------------- VL (OpenVINO GenAI) ----------------
    def load_vl(self) -> None:
        import openvino_genai as ovg

        path = paths.MODELS_DIR / VL_DIR
        if not path.exists():
            raise FileNotFoundError(f"VL 模型缺失: {path}")
        t = time.time()
        self.vl_pipe = ovg.VLMPipeline(str(path), self.device)
        self.load_log.append(f"VL(GenAI) loaded on {self.device} in {time.time()-t:.1f}s")

    def understand(self, frames, prompt: str, max_new_tokens: int = 200) -> str:
        """视觉理解。frames: PIL.Image 列表。prompt 可带 ASR 转写。"""
        import openvino as ov
        import numpy as np

        if self.vl_pipe is None:
            raise RuntimeError("VL 模型未加载")
        import openvino_genai as ovg

        tensors = [ov.Tensor(np.asarray(f.convert("RGB"))) for f in frames]
        cfg = ovg.GenerationConfig()
        cfg.max_new_tokens = max_new_tokens
        return str(self.vl_pipe.generate(prompt, images=tensors, generation_config=cfg))

    # ---------------- ASR ----------------
    def load_asr(self) -> None:
        from optimum.intel import OVModelForSpeechSeq2Seq
        from transformers import AutoProcessor

        for cand in ASR_CANDIDATES:
            path = paths.MODELS_DIR / cand
            if not path.exists():
                continue
            try:
                t = time.time()
                self.asr_model = OVModelForSpeechSeq2Seq.from_pretrained(
                    str(path), device=self.device, export=False)
                self.asr_processor = AutoProcessor.from_pretrained(str(path))
                self.asr_dir = cand
                self.load_log.append(
                    f"ASR({cand}) loaded on {self.device} in {time.time()-t:.1f}s")
                return
            except Exception as exc:  # noqa: BLE001
                self.load_log.append(f"ASR({cand}) failed: {type(exc).__name__}: {exc}")

        raise FileNotFoundError(
            f"无可用 ASR 模型，尝试过: {ASR_CANDIDATES} (dir={paths.MODELS_DIR})")

    def transcribe(self, audio_path: str, language: str = "zh") -> str:
        """转写单个音频片段（<=30s）。长音频由调用方切片。"""
        import soundfile as sf

        wav, sr = sf.read(audio_path, dtype="float32")
        fe = getattr(self.asr_processor, "feature_extractor", None)
        if fe is not None and sr != fe.sampling_rate:
            wav = _resample(wav, sr, fe.sampling_rate)
            sr = fe.sampling_rate

        inputs = self.asr_processor(wav, sampling_rate=sr, return_tensors="pt")
        gen_kw = {}
        if self.asr_dir in WHISPER_DIRS:
            try:
                gen_kw["forced_decoder_ids"] = \
                    self.asr_processor.tokenizer.get_decoder_prompt_ids(
                        language=language, task="transcribe")
            except Exception:  # noqa: BLE001
                pass
        ids = self.asr_model.generate(**inputs, **gen_kw)
        return self.asr_processor.batch_decode(ids, skip_special_tokens=True)[0]


def _resample(wav, src_sr: int, dst_sr: int):
    import numpy as np

    if src_sr == dst_sr:
        return wav
    n = int(len(wav) * dst_sr / src_sr)
    return np.interp(
        np.linspace(0, len(wav) - 1, n), np.arange(len(wav)), wav
    ).astype("float32")


def extract_frames(video: str, num_frames: int, out_dir: str) -> list:
    """ffmpeg 均匀抽帧，返回 PIL.Image 列表。"""
    from PIL import Image

    os.makedirs(out_dir, exist_ok=True)
    dur = float(subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration",
         "-of", "default=noprint_wrappers=1:nokey=1", video],
        capture_output=True, text=True).stdout.strip() or 0)
    step = max(dur / max(num_frames, 1), 0.1)
    for i in range(num_frames):
        subprocess.run(
            ["ffmpeg", "-y", "-v", "error", "-ss", str(i * step), "-i", video,
             "-frames:v", "1", os.path.join(out_dir, f"f{i:02d}.jpg")],
            check=False, capture_output=True)
    files = sorted(f for f in os.listdir(out_dir) if f.endswith(".jpg"))
    return [Image.open(os.path.join(out_dir, f)) for f in files]


def extract_audio(video: str, out_wav: str, sr: int = 16000) -> str:
    subprocess.run(
        ["ffmpeg", "-y", "-v", "error", "-i", video,
         "-ar", str(sr), "-ac", "1", out_wav],
        check=True, capture_output=True)
    return out_wav


def chunk_audio(wav_path: str, chunk_sec: int = 30):
    """长音频切成 <=chunk_sec 的片段，yield (path, start_sec)。"""
    import soundfile as sf

    data, sr = sf.read(wav_path, dtype="float32")
    total = len(data) / sr
    start = 0.0
    idx = 0
    while start < total:
        end = min(start + chunk_sec, total)
        seg = data[int(start * sr):int(end * sr)]
        p = os.path.join(tempfile.gettempdir(), f"va_seg_{idx:04d}.wav")
        sf.write(p, seg, sr)
        yield p, start
        os.remove(p)
        idx += 1
        start = end
