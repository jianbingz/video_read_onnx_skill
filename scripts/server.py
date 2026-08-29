"""server.py — 常驻进程，模型在内存（对齐 local-ai-skill-authoring 的 server 契约，Linux 适配版）

监听 Unix domain socket（Windows 命名管道 `\\.\\pipe\\<name>` 的 Linux 对等物），
后台线程下载并加载模型，状态机：

    starting → downloading → loading → running
                                         ↓
              任一阶段异常 → error     shutdown → exit

操作: status / request / shutdown
"""
import os
import pickle
import socket
import sys
import threading
import time
import traceback

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paths  # noqa: E402


def _cfg(stream) -> None:
    reconfigure = getattr(stream, "reconfigure", None)
    if callable(reconfigure):
        reconfigure(encoding="utf-8")


_cfg(sys.stdout)
_cfg(sys.stderr)

SKILL_NAME = "va-video-understand"
AUTHKEY = SKILL_NAME.encode()

_state = {"state": "starting", "error": None, "pid": os.getpid(),
          "started_at": time.time(), "device": None}
_engine = None
_state_lock = threading.Lock()


def _log(msg: str) -> None:
    paths.ensure_dirs()
    line = (f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] "
            f"[server pid={os.getpid()}] {msg}")
    print(line, file=sys.stderr, flush=True)


def _set(state: str, error: str = None, **kw) -> None:
    with _state_lock:
        _state["state"] = state
        _state["error"] = error
        _state.update(kw)


def _init_models() -> None:
    """后台线程：下载 → 加载模型。"""
    global _engine
    try:
        _set("downloading")
        import model_download

        if not model_download.all_models_ready():
            _log(f"models pending: {model_download.pending_models()}")
            model_download.ensure_models()
        if not model_download.all_models_ready():
            _set("error", f"模型未就绪: {model_download.pending_models()}")
            return

        _set("loading")
        from ov_engine import Engine

        _engine = Engine(device="AUTO")
        _engine.load_vl()
        _engine.load_asr()
        _log("; ".join(_engine.load_log))
        _set("running", device=_engine.device)
        _log("ready")
    except Exception as exc:  # noqa: BLE001
        tb = traceback.format_exc()
        _log(f"init failed:\n{tb}")
        _set("error", f"{type(exc).__name__}: {exc}")


def _handle_request(req: dict) -> dict:
    """执行一次完整推理：ASR 分片转写 → VL 融合。"""
    global _engine
    if _engine is None:
        return {"ok": False, "error": "engine not loaded"}
    try:
        import tempfile

        from ov_engine import chunk_audio, extract_audio, extract_frames

        video = req["video"]
        no_asr = req.get("no_asr", False)
        num_frames = req.get("num_frames", 4)
        max_tokens = req.get("max_tokens", 200)

        t0 = time.time()
        work = tempfile.mkdtemp(prefix="va_")

        transcript = ""
        if not no_asr:
            wav = os.path.join(work, "audio.wav")
            extract_audio(video, wav)
            for seg, _start in chunk_audio(wav, 30):
                transcript += _engine.transcribe(seg)
            transcript = transcript.strip()

        frames = extract_frames(video, num_frames, os.path.join(work, "frames"))

        if transcript:
            prompt = (
                "<video>\n以下是这段视频的语音转写内容：\n"
                f"{transcript}\n\n请结合画面与以上台词，描述这个视频的内容。"
            )
        else:
            prompt = "<video>\n描述这个视频的内容。"

        summary = _engine.understand(frames, prompt, max_new_tokens=max_tokens)

        return {"ok": True, "transcript": transcript, "summary": summary,
                "elapsed_s": time.time() - t0, "device": _engine.device}
    except Exception as exc:  # noqa: BLE001
        _log(f"request failed:\n{traceback.format_exc()}")
        return {"ok": False, "error": f"{type(exc).__name__}: {exc}"}


def _serve_once(conn) -> None:
    try:
        chunks = b""
        while True:
            b = conn.recv(65536)
            if not b:
                break
            chunks += b
        req = pickle.loads(chunks)

        op = req.get("op")
        if op == "status":
            with _state_lock:
                resp = {"ok": True, **_state,
                        "uptime_s": round(time.time() - _state["started_at"], 1)}
        elif op == "request":
            st = _state["state"]
            if st != "running":
                resp = {"ok": False, "error": f"server not ready: {st}"}
            else:
                resp = _handle_request(req)
        elif op == "shutdown":
            resp = {"ok": True, "state": "shutting_down"}
        else:
            resp = {"ok": False, "error": f"unknown op: {op}"}

        conn.sendall(pickle.dumps(resp))
    except Exception as exc:  # noqa: BLE001
        try:
            conn.sendall(pickle.dumps({"ok": False, "error": str(exc)}))
        except OSError:
            pass
    finally:
        try:
            conn.shutdown(socket.SHUT_WR)
        except OSError:
            pass
        conn.close()


def main() -> int:
    paths.ensure_dirs()
    sock_path = paths.SOCKET_PATH
    if sock_path.exists():
        sock_path.unlink()

    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(str(sock_path))
    srv.listen(8)
    _log(f"listening on {sock_path}")

    threading.Thread(target=_init_models, daemon=True).start()

    try:
        while True:
            conn, _ = srv.accept()
            _serve_once(conn)
            with _state_lock:
                if _state["state"] == "shutting_down":
                    break
    except KeyboardInterrupt:
        pass
    finally:
        srv.close()
        if sock_path.exists():
            sock_path.unlink()
        _log("exit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
