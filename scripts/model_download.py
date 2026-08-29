"""模型下载：.partial 目录 + required_files 校验 + 原子改名 + 断点续传。

对齐 openvino-dev-samples/local-ai-skill-authoring 的 model-and-env.md 协议：
    ensure_models() -> 下载到 <dir_name>.partial/
                    -> 校验 required_files
                    -> 原子改名 .partial -> <dir_name>
"""
import json
import os
import shutil
import sys
from pathlib import Path

# server 从 temp 副本运行，info.json 由 client 同步到同目录；
# 若缺失则回退到 skill 安装目录（便于直接以源码方式运行）。
_HERE = Path(__file__).resolve().parent
_SKILL_CANDIDATES = [
    _HERE / "info.json",
    _HERE.parent / "info.json",
    Path(os.environ.get("VA_SKILL_DIR", "")) / "info.json",
]

# 主机基础目录（Marvis 用 %USERPROFILE%\.openvino\，Linux 用 ~/.openvino/）
import paths as _p
BASE_DIR = _p.BASE_DIR
MODELS_DIR = BASE_DIR / "models"
LOG_DIR = _p.LOG_DIR
TEMP_DIR = _p.TEMP_DIR
PENDING_REQUEST = _p.PENDING_REQUEST


def _log(msg: str) -> None:
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    print(f"[model] {msg}", file=sys.stderr, flush=True)


def load_info() -> dict:
    for cand in _SKILL_CANDIDATES:
        if cand and cand.exists():
            with open(cand, encoding="utf-8") as f:
                return json.load(f)
    raise FileNotFoundError(
        f"找不到 info.json，尝试过: {[str(c) for c in _SKILL_CANDIDATES if c]}")


def is_model_complete(model: dict) -> bool:
    """所有 required_files 都存在才算下载完成。"""
    final = MODELS_DIR / model["dir_name"]
    return all((final / rel).exists() for rel in model["required_files"])


def all_models_ready() -> bool:
    return all(is_model_complete(m) for m in load_info()["models"])


def _download_one(model: dict, timeout: float = 480.0) -> bool:
    """下载单个模型到 .partial/，校验后原子改名。返回是否完成。"""
    from modelscope import snapshot_download

    dir_name = model["dir_name"]
    final = MODELS_DIR / dir_name
    partial = MODELS_DIR / f"{dir_name}.partial"

    if is_model_complete(model):
        return True

    MODELS_DIR.mkdir(parents=True, exist_ok=True)
    partial.mkdir(parents=True, exist_ok=True)

    _log(f"downloading {model['model_id']} -> {partial}")
    try:
        snapshot_download(
            model["model_id"],
            local_dir=str(partial),
            # modelscope 内部对已下载分片做续传
        )
    except Exception as exc:  # noqa: BLE001
        _log(f"download failed: {exc}")
        return False

    # 校验 required_files
    missing = [rel for rel in model["required_files"] if not (partial / rel).exists()]
    if missing:
        _log(f"incomplete, missing: {missing}")
        return False

    # 原子改名：防止半成品被误判为完整模型
    if final.exists():
        shutil.rmtree(final)
    os.replace(partial, final)
    _log(f"ready: {final}")
    return True


def ensure_models() -> bool:
    """确保所有模型就绪。返回 True 表示全部完成。"""
    info = load_info()
    ok = True
    for model in info["models"]:
        if not _download_one(model):
            ok = False
    return ok


def pending_models() -> list:
    """返回尚未下载完成的模型列表。"""
    return [m["dir_name"] for m in load_info()["models"] if not is_model_complete(m)]


def model_dir(dir_name: str) -> Path:
    return MODELS_DIR / dir_name
