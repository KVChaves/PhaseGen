"""
Per-cycle event accumulator.

builder.py and objective_builder.py call record_provider() on every
LLM attempt (success or failure).  dashboard_server.py calls reset() at
the start of each cycle and snapshot() at the end, then passes the
snapshot to metrics_writer.record_cycle().

Thread-safe: gerar_objetivo and gerar_intro_speech run in parallel
executor threads inside a single cycle, so the lock is required.
"""
import threading

_lock    = threading.Lock()
_events: list = []
_retries: int = 0


def reset() -> None:
    global _events, _retries
    with _lock:
        _events  = []
        _retries = 0


def record_provider(provider: str, step: str, success: bool) -> None:
    with _lock:
        _events.append({"provider": provider, "step": step, "success": success})


def record_retry() -> None:
    global _retries
    with _lock:
        _retries += 1


def snapshot() -> dict:
    with _lock:
        return {"events": list(_events), "retries": _retries}
