"""device.py — 推理设备选择（对齐 model-and-env.md 的 Device selection）

优先 Intel GPU，其次 NPU，最后 CPU（AI PC 上优先释放 GPU/NPU 算力）。

本机（无 /dev/dri、无 /dev/accel）只会命中 CPU —— GPU/NPU 分支为
代码完整但未经本机实测的路径，需在 Intel AI PC 硬件上验证。
"""
import os
import sys
from pathlib import Path


def _configure_stream_encoding(stream) -> None:
    reconfigure = getattr(stream, "reconfigure", None)
    if callable(reconfigure):
        reconfigure(encoding="utf-8")


_configure_stream_encoding(sys.stdout)
_configure_stream_encoding(sys.stderr)

# 设备优先级：GPU > NPU > CPU
PREFERRED_ORDER = ("GPU", "NPU", "CPU")


def has_gpu() -> bool:
    return Path("/dev/dri").exists()


def has_npu() -> bool:
    return Path("/dev/accel").exists()


def openvino_devices() -> list:
    """OpenVINO 运行时可见的设备列表；未安装 openvino 时返回空。"""
    try:
        import openvino as ov
        return list(ov.Core().available_devices)
    except Exception:  # noqa: BLE001
        return []


def pick_device(requested: str = "AUTO") -> str:
    """选择推理设备。requested 为显式指定时优先尊重（AUTO 除外）。"""
    if requested and requested.upper() != "AUTO":
        want = requested.upper()
        avail = openvino_devices()
        if want in avail:
            return want
        if want == "CPU":
            return "CPU"
        # 请求 GPU/NPU 但运行时不可见 -> 明确回退并告知
        print(f"[device] 请求设备 {want} 不可用（可见: {avail or 'openvino 未安装'}），回退 CPU",
              file=sys.stderr, flush=True)
        return "CPU"

    avail = openvino_devices()
    for dev in PREFERRED_ORDER:
        for a in avail:
            if a.upper().startswith(dev):
                return a
    return "CPU"


def backend_for(device: str) -> str:
    """返回应使用的推理后端。

    - 设备可用且 openvino 已安装 -> openvino
    - 否则 -> onnxruntime（CPU 回退，已验证路径）
    """
    if device == "CPU":
        try:
            import openvino  # noqa: F401
            return "openvino"
        except ImportError:
            return "onnxruntime"
    try:
        import openvino  # noqa: F401
        return "openvino"
    except ImportError:
        return "onnxruntime"


def describe() -> str:
    return (f"GPU={'yes' if has_gpu() else 'no'} "
            f"NPU={'yes' if has_npu() else 'no'} "
            f"openvino_devices={openvino_devices() or 'N/A'}")
