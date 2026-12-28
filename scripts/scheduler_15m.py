#!/usr/bin/env python3
"""雨燕 · 15 分钟统一调度器

背景：WorkBuddy 自动化的 rrule 最小粒度是 1 小时（MINUTELY 不支持），
系统 cron 在本机无写权限且 daemon 未运行。因此项目所有采集任务统一由本脚本
按 :00/:15/:30/:45 对齐执行，每 15 分钟一轮；桌面会话开机自启常驻，
WorkBuddy 每小时的自动化只做「保活检查」。

用法：
  python3 scheduler_15m.py --once      立即执行一轮（带文件锁，避免与常驻轮次重叠）
  python3 scheduler_15m.py --loop      常驻，对齐到 15 分钟边界循环（开机自启）
  python3 scheduler_15m.py --ensure    确认 --loop 存活，不在则拉起（供保活自动化）
  python3 scheduler_15m.py --hour-loop 每小时被唤起后按 15 分钟边界跑最多 4 轮
                                      （WorkBuddy 自动化 rrule 最小 1 小时的兜底）

一轮任务（失败互相隔离，超时即终止，不打印凭据）：
  禅道 Bug 晨报 → 工作邮箱整理 → Plane 工单快照 → widget_data.py 重建
日志：~/.workbuddy/yuyan/state/scheduler_15m.log（仅结果摘要，不含密码/API key）。
"""

import argparse
import fcntl
import os
import subprocess
import sys
import time
from datetime import datetime

HOME = os.path.expanduser(os.environ.get("YUYAN_HOME", "~/.workbuddy/yuyan"))
MAIL_HOME = os.path.expanduser("~/.workbuddy/mail-triage")
STATE_DIR = os.path.join(HOME, "state")
LOG_FILE = os.path.join(STATE_DIR, "scheduler_15m.log")
PID_FILE = os.path.join(STATE_DIR, "scheduler_15m.pid")
LOCK_FILE = "/tmp/yuyan_scheduler_15m.lock"
PY = sys.executable or "python3"

TASKS = [
    ("禅道晨报", [PY, os.path.join(HOME, "zentao_report.py")], 240),
    ("邮箱整理", [PY, os.path.join(MAIL_HOME, "mail_triage.py"), "--apply"], 240),
    ("Plane 快照", [PY, os.path.join(HOME, "plane_snapshot.py"), "--apply"], 120),
    ("数据重建", [PY, os.path.join(HOME, "widget_data.py")], 60),
]


def log(msg: str) -> None:
    line = f"[{datetime.now().astimezone().isoformat(timespec='seconds')}] {msg}"
    print(line, flush=True)
    try:
        os.makedirs(STATE_DIR, exist_ok=True)
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(line + "\n")
        # 日志只保留最近 2000 行，避免长期常驻撑大
        with open(LOG_FILE, encoding="utf-8") as f:
            lines = f.readlines()
        if len(lines) > 2000:
            with open(LOG_FILE, "w", encoding="utf-8") as f:
                f.writelines(lines[-2000:])
    except OSError:
        pass


def run_once() -> None:
    """拿非阻塞文件锁，避免 --once（保活自动化）与常驻 --loop 轮次重叠。"""
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(LOCK_FILE, "w", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            log("已有轮次在执行，跳过本轮")
            return
        try:
            started = time.monotonic()
            results = []
            for name, cmd, timeout in TASKS:
                t0 = time.monotonic()
                try:
                    r = subprocess.run(cmd, capture_output=True, text=True,
                                       timeout=timeout, cwd=HOME)
                    out = (r.stdout or "").strip().splitlines()
                    summary = out[-1][:160] if out else ""
                    if r.returncode != 0:
                        err = (r.stderr or "").strip().splitlines()
                        summary = ("失败: " + (err[-1][:140] if err
                                               else f"exit {r.returncode}"))
                    results.append(f"{name}={'OK' if r.returncode == 0 else 'FAIL'}")
                    log(f"  {name} {'OK' if r.returncode == 0 else 'FAIL'} "
                        f"({time.monotonic() - t0:.1f}s) {summary}")
                except subprocess.TimeoutExpired:
                    results.append(f"{name}=TIMEOUT")
                    log(f"  {name} TIMEOUT（>{timeout}s）")
                except OSError as exc:
                    results.append(f"{name}=ERROR")
                    log(f"  {name} ERROR {type(exc).__name__}")
            log(f"一轮完成（{time.monotonic() - started:.1f}s）：" + " ".join(results))
        finally:
            fcntl.flock(lock, fcntl.LOCK_UN)


def next_boundary() -> float:
    """下一个 15 分钟边界（:00/:15/:30/:45）的 epoch 秒。"""
    now = time.time()
    return now - (now % 900) + 900


def loop() -> None:
    with open(PID_FILE, "w", encoding="utf-8") as f:
        f.write(str(os.getpid()))
    log(f"15 分钟调度器启动 pid={os.getpid()}，任务 {len(TASKS)} 项")
    try:
        while True:
            delay = next_boundary() - time.time()
            if delay > 0:
                time.sleep(delay)
            run_once()
    finally:
        try:
            os.unlink(PID_FILE)
        except OSError:
            pass


def alive() -> bool:
    try:
        with open(PID_FILE, encoding="utf-8") as f:
            pid = int(f.read().strip())
        os.kill(pid, 0)
        # 确认是调度器本身，而不是 PID 复用的无关进程
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            cmd = f.read()
        return b"scheduler_15m.py" in cmd and b"--loop" in cmd
    except (OSError, ValueError):
        return False


def hour_loop() -> None:
    """被 HOURLY 自动化唤起：立即跑一轮，再在本小时剩余的每个 15 分钟边界各跑一轮。

    平台 rrule 最小 1 小时，用这个模式把「每小时一次」展开成「每 15 分钟一次」；
    与开机自启的 --loop 通过文件锁互斥，不会重复执行同一轮。
    """
    hour_end = time.time() - (time.time() % 3600) + 3600
    log("小时循环启动（15 分钟 × 最多 4 轮）")
    run_once()
    while True:
        delay = next_boundary() - time.time()
        if time.time() + delay >= hour_end - 5:
            break
        if delay > 0:
            time.sleep(delay)
        run_once()
    log("小时循环结束")


def ensure() -> None:
    if alive():
        log("保活检查：调度器已在运行")
        print("调度器已在运行")
        return
    log("保活检查：调度器未运行，拉起 --loop")
    subprocess.Popen(
        [PY, os.path.abspath(__file__), "--loop"],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, start_new_session=True, cwd=HOME,
    )
    time.sleep(1)
    print("调度器已拉起" if alive() else "调度器拉起失败，请查看日志")


def main() -> None:
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--once", action="store_true")
    g.add_argument("--loop", action="store_true")
    g.add_argument("--ensure", action="store_true")
    g.add_argument("--hour-loop", action="store_true")
    args = ap.parse_args()
    if args.once:
        run_once()
    elif args.loop:
        loop()
    elif args.hour_loop:
        hour_loop()
    else:
        ensure()


if __name__ == "__main__":
    main()
