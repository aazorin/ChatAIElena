"""Rebuild a private delivery from committed sources and selected local transcripts."""
from pathlib import Path
import json
import os
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
NAME = "ChatAIElena"
DELIVERY = ROOT / "Delivery"
SESSIONS = Path(os.getenv("CODEX_HOME", Path.home() / ".codex")) / "sessions"
KEY = Path("App/Access.bin")
PERSONAL = re.compile(r"(?i)(?:/Users/[^/\s\"'\\]+|[\w.+-]+@[\w.-]+\.[a-z]{2,}|"
                      r"\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b|"
                      r"/(?:private/)?var/folders/[^/]+/[^/\s]+|\bMBP-[\w.-]+)")
CREDENTIAL = re.compile(r"(?i)(?:(?:gsk_|sk-|xai-|gh[pousr]_|github_pat_|AIza)[a-z0-9_-]{16,}|"
                        r"Bearer\s+[-\w.]{16,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|"
                        r"https?://[^/\s]+:[^/\s]+@|(?:token|api[_-]?key|password)=[^\s&\"']{12,})")


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def git(folder, *args):
    env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
    return subprocess.check_output(["git", "-C", str(folder), *args], env=env)


def clean(text):
    if text.startswith("## Computer Use\n") or re.match(r"^[0-9a-f]{8} .*subagent", text):
        return "[служебные сведения инструмента удалены]"
    text = re.sub(r"<environment_context>.*?</environment_context>", "[локальное окружение]", text, flags=re.S)
    text = re.sub(r"\b[0-9a-f]{32,}\b", "[id]", text)
    text = CREDENTIAL.sub("[credential]", text)
    text = PERSONAL.sub("[private]", text)
    text = re.sub(r"(?i)\b" + re.escape(Path.home().name) + r"\b", "[user]", text)
    text = re.sub(r"(?i)\b(?:call_|fc_|msg_)[a-z0-9_-]{12,}", "[id]", text)
    return text.replace("\x00", "")


def blocks(items, allow_screens):
    if isinstance(items, str):
        return clean(items)
    result = []
    for block in items:
        if "text" in block:
            result.append({"type": block["type"], "text": clean(block["text"])})
        elif allow_screens and block["type"] == "input_image" and block["image_url"].startswith("data:image/"):
            result.append({"type": "input_image", "image_url": block["image_url"]})
        else:
            result.append({"type": "redacted", "text": "[личное вложение скрыто]"})
    return result


def transcript(path, session_id, dest, allow_screens):
    events = []
    complete = False
    calls = {}
    with path.open() as source:
        meta = json.loads(next(source))["payload"]
        require(meta["id"] == session_id and Path(meta["cwd"]).resolve() == ROOT, "Чужой журнал")
        for line in source:
            if not line.endswith("\n"):
                complete = False
                break
            record = json.loads(line)
            data = record["payload"]
            kind = data.get("type")
            if record["type"] == "event_msg":
                if kind == "task_started":
                    complete = False
                if kind == "task_complete":
                    complete = True
            if record["type"] != "response_item":
                continue
            event = {"timestamp": record["timestamp"], "type": kind}
            if kind == "message" and data["role"] in ("user", "assistant"):
                if data.get("phase") == "analysis":
                    continue
                event.update(role=data["role"], content=blocks(data["content"], False))
                complete = data.get("phase") == "final_answer"
            elif kind in ("function_call", "custom_tool_call"):
                event.update(name=data["name"], input=clean(data.get("input", data.get("arguments", ""))))
                complete = False
            elif kind in ("function_call_output", "custom_tool_call_output"):
                event["output"] = blocks(data["output"], allow_screens)
            else:
                continue
            if data.get("call_id"):
                event["call"] = calls.setdefault(data["call_id"], len(calls) + 1)
            events.append(event)
    require(any(e.get("role") == "user" for e in events), "Пустой журнал")
    with dest.open("w") as output:
        for event in events:
            output.write(json.dumps(event, ensure_ascii=False) + "\n")
    print(dest.name, len(events), "записей")
    return complete


def logs(target, issues):
    index = ROOT / "Private/sessions.txt"
    require(index.exists(), "Нужен локальный Private/sessions.txt с датами и ID сессий")
    target.mkdir()
    rows = index.read_text().splitlines()
    require(len(rows) >= 2, "Проверьте список сессий разработки и настройки ключа")
    for i, row in enumerate(rows, 1):
        day, session_id = row.split()
        require(re.fullmatch(r"\d{4}/\d{2}/\d{2}", day) and re.fullmatch(r"[a-f0-9-]{36}", session_id),
                "Неверный формат записи сессии")
        matches = list((SESSIONS / day).glob("*-" + session_id + ".jsonl"))
        require(len(matches) == 1, "Не найден однозначный журнал сессии")
        if not transcript(matches[0], session_id, target / f"codex-{i}.jsonl", i == 1):
            issues.append(f"Сессия {i} ещё не завершена")


def audit(repo):
    # Inspect every reachable blob including files deleted in later commits.
    for row in git(repo, "rev-list", "--objects", "HEAD").decode().splitlines():
        oid, _, name = row.partition(" ")
        kind = git(repo, "cat-file", "-t", oid).strip()
        if kind not in (b"blob", b"commit"):
            continue
        data = git(repo, "cat-file", "-p", oid)
        require(not CREDENTIAL.search(data.decode(errors="ignore")), "Проверьте секреты в истории Git")
        require(name != str(KEY) and not name.startswith(("Private/", "ai-logs/")), "Личные файлы в Git")
    config = (repo / ".git/config").read_text()
    require("@" not in config and str(ROOT) not in config and not CREDENTIAL.search(config),
            "Проверьте конфигурацию Git")
    require(not git(repo, "remote").strip(), "В копии остался remote")
    for file in repo.rglob("*"):
        require(not file.is_symlink(), "Символическая ссылка в копии")
        if not file.is_file() or ".git" in file.relative_to(repo).parts or file == repo / KEY:
            continue
        data = file.read_bytes().decode(errors="ignore")
        require(not CREDENTIAL.search(data), f"Проверьте секреты в {file.name}")
        require(str(Path.home()) not in data, f"Домашний каталог в {file.name}")


def verify(repo):
    git(repo, "fsck", "--full", "--strict")
    require(git(repo, "rev-list", "HEAD") == git(ROOT, "rev-list", "HEAD"), "История не совпала")
    require(not git(repo, "status", "--porcelain"), "Есть незаписанные изменения")
    require(os.access(repo / "Build.command", os.X_OK), "Нет прав запуска")
    require(len(list((repo / "ai-logs").glob("*.jsonl"))) >= 2, "Нет журналов")
    require(not (repo / "Private").exists(), "Личный каталог в ZIP")
    if (ROOT / KEY).exists():
        require((repo / KEY).read_bytes() == (ROOT / KEY).read_bytes(), "Ресурс не совпал")
    audit(repo)


def check_legacy(repo, issues):
    # If an iOS 18 device becomes available later, test this checkout automatically.
    devices = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
    legacy = [(runtime, d) for runtime, group in devices.items() for d in group
              if ".iOS-18-" in runtime and d["name"].startswith("iPhone")]
    if not legacy:
        issues.append("Нет доступного симулятора iOS 18.x")
        return
    runtime, device = max(legacy, key=lambda pair: (pair[0], pair[1]["state"] == "Booted"))
    with tempfile.TemporaryDirectory(prefix="Elena 18 ") as temp:
        copy = Path(temp) / NAME
        shutil.copytree(repo, copy, ignore=shutil.ignore_patterns(".git", "ai-logs"))
        subprocess.run(["xcodegen", "generate"], cwd=copy, check=True)
        outcome = subprocess.run([
            "xcodebuild", "-quiet", "-project", NAME + ".xcodeproj", "-scheme", NAME,
            "-destination", "platform=iOS Simulator,id=" + device["udid"],
            "-derivedDataPath", ".build", "-parallel-testing-enabled", "NO", "test"
        ], cwd=copy)
        if outcome.returncode:
            issues.append("Тесты на iOS 18.x не прошли")
        else:
            (repo / "ai-logs/ios18.txt").write_text(
                f"XCTest passed on {device['name']} ({runtime})\n")


def build_and_launch(repo):
    subprocess.run([str(repo / "Build.command")], cwd=repo.parent, check=True)
    app = repo / ".build/Build/Products/Debug-iphonesimulator/ChatAIElena.app"
    if (repo / KEY).exists():
        require((app / KEY.name).read_bytes() == (repo / KEY).read_bytes(), "Ресурс не вошёл в приложение")
    sim = ["xcrun", "simctl"]
    devices = json.loads(subprocess.check_output(sim + ["list", "devices", "available", "-j"]))["devices"]
    phones = [(runtime, d) for runtime, group in devices.items() for d in group
              if "iOS-" in runtime and d["name"].startswith("iPhone")]
    require(phones, "Нет доступного iPhone Simulator")
    runtime, phone = max(phones, key=lambda pair: (pair[1]["state"] == "Booted", pair[0], pair[1]["name"]))
    uid = phone["udid"]
    subprocess.run(sim + ["bootstatus", uid, "-b"], check=True)
    subprocess.run(sim + ["install", uid, str(app)], check=True)
    subprocess.run(sim + ["launch", "--terminate-running-process", uid, "com.test.ChatAIElena"], check=True)
    print("Запущено", phone["name"], runtime)


def main():
    os.umask(0o077)
    require(not git(ROOT, "status", "--porcelain"), "Сначала проверьте и закоммитьте изменения проекта")
    require(git(ROOT, "branch", "--show-current").strip() == b"main", "Ожидалась ветка main")
    issues = []
    DELIVERY.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="Elena ZIP ") as temp:
        base = Path(temp)
        repo = base / NAME
        repo.mkdir()
        git(repo, "init", "-q", "-b", "main", "--template=")
        git(repo, "config", "core.logAllRefUpdates", "false")
        git(repo, "fetch", "-q", "--no-write-fetch-head", "--no-tags", "--update-head-ok", str(ROOT), "refs/heads/main:refs/heads/main")
        git(repo, "read-tree", "-m", "-u", "HEAD")
        git(repo, "config", "core.logAllRefUpdates", "true")
        if (ROOT / KEY).is_file() and (ROOT / KEY).stat().st_size > 0:
            require(not (ROOT / KEY).is_symlink(), "Проверьте расположение Access.bin")
            shutil.copyfile(ROOT / KEY, repo / KEY)
        else:
            issues.append("Нет ключа")
        logs(repo / "ai-logs", issues)
        if any("[ ]" in line and "iOS 18.x" not in line for line in (repo / "docs/PLAN.md").read_text().splitlines()):
            issues.append("Есть незавершённые пункты плана")
        check_legacy(repo, issues)
        if issues:
            print("Черновик.", *issues, sep="\n")
        name = NAME + ("-DRAFT" if issues else "") + ".zip"
        archive = base / name
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as output:
            for file in sorted(repo.rglob("*")):
                if file.is_file():
                    output.write(file, file.relative_to(base))
        with zipfile.ZipFile(archive) as check:
            require(check.testzip() is None, "Ошибка CRC")
        unpacked = base / "Проверка сборки"
        subprocess.run(["/usr/bin/unzip", "-qq", str(archive), "-d", str(unpacked)], check=True)
        checked = unpacked / NAME
        verify(checked)
        build_and_launch(checked)
        # Publish locally only after the extracted copy has passed all checks.
        pending = DELIVERY / (name + ".part")
        shutil.copyfile(archive, pending)
        pending.replace(DELIVERY / name)
        print(DELIVERY / name)


if __name__ == "__main__":
    main()
