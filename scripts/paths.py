"""paths.py — 主机基础目录（persistent base dir）

Marvis 参考实现用 %USERPROFILE%\\.openvino\\；本 host（Linux）用可持久化的
/mnt/workspace/.openvino/（可用 OPENVINO_BASE_DIR 环境变量覆盖）。

⚠️ 不要用 $HOME/.openvino —— 在容器/沙箱里 $HOME 通常落在非持久化的
overlay 层，重启后 venv 与已下载模型都会丢失。
"""
import os
from pathlib import Path

DEFAULT_BASE = "/mnt/workspace/.openvino"


def base_dir() -> Path:
    return Path(os.environ.get("OPENVINO_BASE_DIR", DEFAULT_BASE))


SKILL_NAME = "va-video-understand"
BASE_DIR = base_dir()
VENV_DIR = BASE_DIR / "venv" / SKILL_NAME
MODELS_DIR = BASE_DIR / "models"
TEMP_DIR = BASE_DIR / "temp" / SKILL_NAME
LOG_DIR = BASE_DIR / "log"
PENDING_REQUEST = BASE_DIR / f"{SKILL_NAME}-pending-request.json"
SOCKET_PATH = BASE_DIR / f"{SKILL_NAME}.sock"

VENV_PYTHON = VENV_DIR / "bin" / "python"


def ensure_dirs() -> None:
    for d in (BASE_DIR, VENV_DIR.parent, MODELS_DIR, TEMP_DIR, LOG_DIR):
        d.mkdir(parents=True, exist_ok=True)
