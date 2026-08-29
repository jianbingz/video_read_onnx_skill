"""client.py — 短生命周期客户端（对齐 local-ai-skill-authoring 的 client 契约，Linux 适配版）

职责：
  - 把 scripts/ 同步到 temp 工作目录（热更新安全）
  - 确保 server 在运行（standalone：自行 spawn / 监控）
  - 经 Unix domain socket（Windows 命名管道的对等物）与 server 通信
  - 处理下载超时：保存 pending request，打印 --continue 提示，退出码 3

退出码: 0 成功 | 1 一般错误 | 2 通信错误 | 3 模型下载中，需 --continue
"""
import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

# ---- UTF-8（必须，否则中文输出乱码）----
def _configure_stream_encoding(stream) -> None:
    reconfigure = getattr(stream, "reconfigure", None)
    if callable(reconfigure):
        reconfigure(encoding="utf-8")


_configure_stream_encoding(sys.stdout)
_configure_stream_encoding(sys.stderr)

SKILL_NAME = "va-video-understand"
SCRIPT_DIR = Path(__file__).resolve().parent
SKILL_DIR = SCRIPT_DIR.parent

import paths as _p
BASE_DIR = _p.BASE_DIR
LOG_DIR = _p.LOG_DIR
TEMP_DIR = _p.TEMP_DIR
PENDING_REQUEST = _p.PENDING_REQUEST
SOCKET_PATH = _p.SOCKET_PATH
AUTHKEY = SKILL_NAME.encode()
DOWNLOAD_WAIT_TIMEOUT = 480.0   # 等待模型下载最长时间（秒）
CONNECT_TIMEOUT = 5.0
ERROR_RETRY_MAX = 3


def _log(msg: str) -> None:
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    line = f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] [client pid={os.getpid()}] {msg}"
    print(line, file=sys.stderr, flush=True)


def sync_runtime_scripts() -> None:
    """把 scripts/ 同步到 temp 目录，server 从 temp 运行以支持热更新。

    info.json 也要同步 —— server 在 temp 里按自身路径查找它。
    """
    TEMP_DIR.mkdir(parents=True, exist_ok=True)
    files = list(SCRIPT_DIR.glob("*.py")) + [SKILL_DIR / "info.json"]
    for f in files:
        if not f.exists():
            continue
        dst = TEMP_DIR / f.name
        if not dst.exists() or dst.read_bytes() != f.read_bytes():
            shutil.copy2(f, dst)


def _server_alive() -> bool:
    if not SOCKET_PATH.exists():
        return False
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(CONNECT_TIMEOUT)
            s.connect(str(SOCKET_PATH))
        return True
    except OSError:
        return False


def ensure_server(venv_python: str) -> None:
    """standalone 模式：client 自行 spawn server（无 server-dog 进程管理器）。"""
    if _server_alive():
        return
    _log("starting server")
    TEMP_DIR.mkdir(parents=True, exist_ok=True)
    log_file = LOG_DIR / f"{SKILL_NAME}-server-py-{time.strftime('%Y%m%d-%H%M%S')}.log"
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    with open(log_file, "w", encoding="utf-8") as lf:
        subprocess.Popen(
            [venv_python, str(TEMP_DIR / "server.py")],
            stdout=lf, stderr=lf, start_new_session=True,
        )


def _send(payload: dict) -> dict:
    """one request per connection: send -> recv -> close."""
    import pickle
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(300.0)
            s.connect(str(SOCKET_PATH))
            s.sendall(pickle.dumps(payload))
            s.shutdown(socket.SHUT_WR)
            chunks = b""
            while True:
                b = s.recv(65536)
                if not b:
                    break
                chunks += b
        return pickle.loads(chunks)
    except OSError as exc:
        return {"ok": False, "error": f"connection error: {exc}"}


def wait_ready(deadline: float) -> dict:
    """等待 server 就绪，同时处理 downloading/loading/error 状态。"""
    while time.time() < deadline:
        if not _server_alive():
            time.sleep(1.0)
            continue
        st = _send({"op": "status"})
        if not st.get("ok"):
            time.sleep(1.0)
            continue
        state = st.get("state")
        if state == "running":
            return st
        if state == "error":
            return st
        # downloading / loading -> 继续等
        sys.stderr.write(f"\r  模型状态: {state} ... ")
        sys.stderr.flush()
        time.sleep(2.0)
    return {"ok": False, "state": "timeout", "error": "wait timeout"}


def save_pending(args: dict) -> None:
    PENDING_REQUEST.parent.mkdir(parents=True, exist_ok=True)
    PENDING_REQUEST.write_text(json.dumps(args, ensure_ascii=False), encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="VA Video Understand client")
    ap.add_argument("video", nargs="?", help="视频路径")
    ap.add_argument("--continue", dest="cont", action="store_true",
                    help="续传模型并继续上次未完成的请求")
    ap.add_argument("--no-asr", action="store_true", help="跳过语音转写")
    ap.add_argument("--num-frames", type=int, default=4)
    ap.add_argument("--max-tokens", type=int, default=200)
    ap.add_argument("--device", default="AUTO", help="AUTO/GPU/NPU/CPU")
    ap.add_argument("--output", default="")
    args = ap.parse_args()

    # --continue: 读取上次未完成的请求
    if args.cont and not args.video and PENDING_REQUEST.exists():
        saved = json.loads(PENDING_REQUEST.read_text(encoding="utf-8"))
        args.video = saved.get("video", "")
        args.no_asr = saved.get("no_asr", False)
        args.num_frames = saved.get("num_frames", 4)
        args.max_tokens = saved.get("max_tokens", 200)
        args.device = saved.get("device", "AUTO")
        args.output = saved.get("output", "")
        print(f"  继续上次请求: {args.video}")

    if not args.video:
        print("❌ 缺少视频路径。用法: bash scripts/run.sh <视频路径>", file=sys.stderr)
        return 1

    video = str(Path(args.video).expanduser())
    if not os.path.isfile(video):
        print(f"❌ 视频文件不存在: {video}", file=sys.stderr)
        return 1
    if not shutil.which("ffprobe"):
        print("❌ 未找到 ffprobe，请先安装: sudo apt-get install -y ffmpeg", file=sys.stderr)
        return 1

    venv_python = sys.executable
    sync_runtime_scripts()
    ensure_server(venv_python)

    print("  等待服务就绪 ...", file=sys.stderr)
    st = wait_ready(time.time() + DOWNLOAD_WAIT_TIMEOUT)

    if st.get("state") == "error":
        print(f"❌ 服务初始化失败: {st.get('error', 'unknown')}", file=sys.stderr)
        return 1

    if st.get("state") == "timeout" or not st.get("ok"):
        # 模型仍在下载 -> 退出码 3 + 提示 --continue
        save_pending({"video": video, "no_asr": args.no_asr,
                      "num_frames": args.num_frames, "max_tokens": args.max_tokens,
                      "device": args.device, "output": args.output})
        print("\n模型正在下载，请用命令 'bash scripts/run.sh --continue' 继续运行")
        return 3

    device = st.get("device", "CPU")
    print(f"  推理设备: {device}", file=sys.stderr)

    request = {"op": "request", "video": video, "no_asr": args.no_asr,
               "num_frames": args.num_frames, "max_tokens": args.max_tokens,
               "device": args.device}

    for attempt in range(1, ERROR_RETRY_MAX + 1):
        resp = _send(request)
        if resp.get("ok"):
            text = resp.get("transcript", "")
            summary = resp.get("summary", "")
            print("\n" + "=" * 70)
            print("【语音转写】")
            print(text if text else "（已跳过 ASR）")
            print("-" * 70)
            print("【画面理解】")
            print(summary)
            print("=" * 70)
            print(f"\n耗时: {resp.get('elapsed_s', 0):.1f}s | 设备: {resp.get('device', 'CPU')}")
            if args.output:
                out = Path(args.output).expanduser()
                out.write_text(
                    f"【语音转写】\n{text}\n\n【画面理解】\n{summary}\n", encoding="utf-8")
                print(f"结果已保存: {out}")
            if PENDING_REQUEST.exists():
                PENDING_REQUEST.unlink()
            return 0
        if attempt < ERROR_RETRY_MAX:
            _log(f"request failed (attempt {attempt}): {resp.get('error')}; retrying")
            time.sleep(2.0)
        else:
            print(f"❌ 推理失败: {resp.get('error')}", file=sys.stderr)

    return 2 if not resp.get("ok") else 0


if __name__ == "__main__":
    sys.exit(main())
