"""把已创建的 Git Outpost 注册到本机 Orca，准备一份未发送的 Codex Chat 草稿。"""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys


def orca(*args):
    cli = os.environ.get("ORCA_CLI_COMMAND") or ("orca" if sys.platform == "darwin" else "orca-ide")
    proc = subprocess.run(
        [cli, *args, "--environment", "local", "--json"], capture_output=True, text=True, timeout=60
    )
    try:
        reply = json.loads(proc.stdout)
    except ValueError:
        raise RuntimeError(proc.stderr.strip() or "Orca 未返回 JSON") from None
    if proc.returncode or reply.get("ok") is not True:
        error = reply.get("error") or {}
        data = error.get("data") or {}
        # 只按 Orca 的操作 ID 重放一次，避免重复新建会话。
        if (
            args[:2] == ("agent", "launch")
            and "--retry-launch" not in args
            and data.get("retrySafe") is True
            and data.get("operationId")
        ):
            return orca(*args, "--retry-launch", data["operationId"])
        raise RuntimeError(f"{' '.join(args[:2])} 失败，{error or proc.stderr}")
    return reply["result"]


def project_name(path):
    report = subprocess.check_output(["gop", "--no-color", "-C", str(path), "status"], text=True)
    info = dict(row.split(": ", 1) for row in report.splitlines() if ": " in row)
    if info.get("context") != "outpost" or info["outpost"] != str(path):
        raise RuntimeError("请指定 Git Outpost 根目录")
    return Path(info["source"]).name


def workspace(path, name, issue, resume):
    listing = orca("worktree", "ps", "--limit", "10000")
    if listing["truncated"] is not False:
        raise RuntimeError("Orca 工作区列表不完整")
    local = [w for w in listing["worktrees"] if w["hostId"] == "local"]
    existing = [w for w in local if w["path"] == path]
    if resume:
        if len(existing) != 1 or existing[0]["displayName"] != name:
            raise RuntimeError("未找到路径和名称一致的唯一工作区")
        return existing[0]["worktreeId"]
    if existing or any(
        (w["displayName"] or "").replace(".", "_") == name.replace(".", "_") for w in local
    ):
        raise RuntimeError("Orca 已有同路径或同名工作区，请核对已有会话")

    repo = orca("repo", "add", "--kind", "git", "--path", path)["repo"]
    if repo["path"] != path or not repo["id"]:
        raise RuntimeError("Orca 返回的仓库与目标不符")
    wid = f"{repo['id']}::{path}"
    print(f"Orca workspace  {wid}", flush=True)
    link = ["--issue", str(issue)] if issue else []
    result = orca("worktree", "set", "--worktree", "id:" + wid, "--display-name", name, *link)
    work = result["worktree"]
    if work["id"] != wid or work["path"] != path or work["displayName"] != name:
        raise RuntimeError("Orca 返回的工作区与目标不符")
    return wid


def create_chat(wid, title):
    launch = orca(
        "agent", "launch", "--agent", "codex", "--surface", "chat", "--worktree", "id:" + wid
    )
    chat = launch["outcome"]
    if launch["worktreeId"] != wid or chat["kind"] != "structured" or not chat.get("sessionId"):
        raise RuntimeError("未在目标工作区得到 Codex Chat，已停止")
    session = chat["sessionId"]
    print(f"Codex Chat  {session}", flush=True)
    rename = orca("chat", "rename", "--session", session, "--name", title)
    if rename["applied"] is not True or rename["name"] != title:
        raise RuntimeError("未确认 Chat 名称")
    return session


def check_empty_history(session):
    chat = orca("agent", "read", "orca_session_id:" + session, "--limit", "1")
    if (
        chat["orcaSessionId"] != session
        or chat["kind"] != "chat"
        or chat["agent"] != "codex"
        or chat["entries"] != []
        or chat["limited"] is not False
    ):
        raise RuntimeError("无法确认目标是零条消息的 Codex Chat")
    print("已确认 Codex Chat 消息数为零", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("outpost", type=Path)
    parser.add_argument("title")
    parser.add_argument("--issue", type=int)
    parser.add_argument("--session", help="仅补填本次已创建的空白会话")
    args = parser.parse_args()
    prompt = sys.stdin.read().strip()
    if not prompt or not args.title.strip() or (args.issue is not None and args.issue < 1):
        parser.error("需要非空草稿、标题和有效的 Issue 编号（如有）")
    path = args.outpost.resolve(strict=True)
    title = f"#{args.issue} {args.title}" if args.issue else args.title
    name = f"{project_name(path)} {title}"
    print(f"工作区  {name}\nChat  {title}", flush=True)
    wid = workspace(str(path), name, args.issue, args.session)
    session = args.session or create_chat(wid, title)
    check_empty_history(session)

    # 通过 stdin 传 JSON，用户的 Prompt 不进入命令行或 PowerShell 代码。
    script = Path(__file__).with_name("fill-draft.ps1").read_text(encoding="utf-8")
    data = json.dumps(dict(worktree=wid, title=title, prompt=prompt))
    # dotfiles 可让 WSL 不继承 Windows 的 PATH。
    powershell = (
        shutil.which("powershell.exe")
        or "/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
    )
    if not os.access(powershell, os.X_OK):
        raise RuntimeError("没有 Windows PowerShell，请在当前对话中提供草稿")
    try:
        result = subprocess.run(
            [powershell, "-NoProfile", "-NoLogo", "-NonInteractive", "-Command", script],
            input=data,
            text=True,
            stdout=subprocess.PIPE,
            timeout=35,
        )
        if result.returncode or result.stdout.strip() != "DRAFT_VERIFIED":
            raise RuntimeError("桌面草稿未核实，请保留已有输入并检查目标窗口")
        print("输入框已回读，草稿内容匹配", flush=True)
    finally:
        check_empty_history(session)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.SubprocessError, KeyError, TypeError) as error:
        sys.exit(f"准备未完成，先检查已创建的资源。{error}")
