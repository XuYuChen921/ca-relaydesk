"""记录单轮开始和结束之间的项目变化，不把项目原有的未提交改动算进来。"""

import difflib
import os
import stat
import time
from pathlib import Path

SKIP_DIRS = {".git", ".hg", ".svn", "node_modules", ".build", ".swiftpm", "__pycache__",
             ".gradle", ".venv", "venv", ".cache", "DerivedData", "Library", "Temp", "obj",
             "Logs", "Builds", "target", ".next", "dist", ".ssh", ".gnupg"}
PRIVATE_NAMES = {"credentials.json", "id_rsa", "id_ed25519", ".netrc", ".npmrc", ".pypirc"}
BINARY = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".mp4", ".mov", ".zip", ".pdf",
          ".dll", ".dylib", ".o", ".wav", ".mp3", ".fbx", ".icns", ".ttf", ".otf"}


def allowed(name):
    return not (name in PRIVATE_NAMES or name == ".env" or name.startswith(".env.") or
                Path(name).suffix.lower() in {".p12", ".pem", ".key", ".mobileprovision"})


def text_content(path, size):
    if size > 90000 or path.suffix.lower() in BINARY:
        return None
    try:
        if path.is_symlink():
            return None
        with path.open("rb") as fh:
            raw = fh.read(90001)
        if len(raw) > 90000 or b"\0" in raw:
            return None
        return raw.decode("utf-8")
    except (UnicodeError, OSError):
        return None


def snapshot(root, keep_text=False):
    records, content = {}, {}
    complete = True
    budget = 6 * 1024 * 1024
    deadline = time.monotonic() + 2.5
    def inaccessible(_):
        nonlocal complete
        complete = False
    for base, dirs, files in os.walk(root, followlinks=False, onerror=inaccessible):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS and not d.endswith((".app",".xcarchive")))
        for name in sorted(files):
            if len(records) >= 30000 or time.monotonic() > deadline:
                return records, content, False
            if not allowed(name):
                continue
            path = Path(base) / name
            try:
                st = path.lstat()
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode):
                continue
            key = str(path.relative_to(root))
            records[key] = (st.st_size, st.st_mtime_ns, st.st_ctime_ns)
            if keep_text and st.st_size <= budget:
                src = text_content(path, st.st_size)
                if src is not None:
                    content[key] = src
                    budget -= st.st_size
    return records, content, complete


def compare(root, first, last):
    before, texts, full_before = first
    after, _, full_after = last
    output = []
    count = 0
    for name in sorted(before.keys() | after.keys()):
        prior, curr = before.get(name), after.get(name)
        if prior == curr:
            continue
        path = root / name
        if curr is None and not full_after and path.exists():
            continue
        if prior is None and not full_before:
            continue
        current = "" if curr is None else text_content(path, curr[0])
        old = "" if prior is None else texts.get(name)
        if old is not None and current is not None and old == current and prior and curr:
            continue
        count += 1
        if count > 25:
            continue
        label = "新增" if prior is None else "删除" if curr is None else "变更"
        lines = [label + "  " + name]
        if old is not None and current is not None:
            changes = difflib.unified_diff(old.splitlines(keepends=True), current.splitlines(keepends=True),
                                           fromfile="a/"+name, tofile="b/"+name, n=2)
            detail = "".join(changes)
            if detail:
                lines.append(detail[:4000] + ("\n…（补丁已截短）" if len(detail)>4000 else ""))
        else:
            lines.append("文件大小：" + str(prior[0] if prior else 0) + " → " + str(curr[0] if curr else 0) + " 字节")
        output.append("\n".join(lines))
    if count > 25:
        output.append("还有 " + str(count-25) + " 个文件未展开。")
    if not full_before or not full_after:
        output.append("项目较大或部分目录无法读取，此处只列出已覆盖文件的变化。")
    return "\n\n".join(output)
