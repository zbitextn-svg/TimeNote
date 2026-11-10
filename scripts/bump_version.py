#!/usr/bin/env python3
"""统一更新版本号。

Sources/TimeNoteApp/AppInfo.swift 是版本号的唯一来源：打包脚本 package_app.sh、
iPhone 工程生成脚本 gen_ios_project.py 都从这里读取。本脚本把它改成新版本，
同时更新 README.md / CLAUDE.md 里写着的「当前版本」，并重新生成 iPhone 工程。

用法：
    python3 scripts/bump_version.py            # 默认 patch：1.3.0 → 1.3.1
    python3 scripts/bump_version.py minor      # 1.3.1 → 1.4.0
    python3 scripts/bump_version.py major      # 1.4.0 → 2.0.0
    python3 scripts/bump_version.py 1.5.2      # 指定版本
    python3 scripts/bump_version.py --show     # 只显示当前版本
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_INFO = os.path.join(ROOT, "Sources", "TimeNoteApp", "AppInfo.swift")
VERSION_PATTERN = re.compile(r'static let version = "(\d+)\.(\d+)\.(\d+)"')


def read_version():
    with open(APP_INFO, encoding="utf-8") as f:
        match = VERSION_PATTERN.search(f.read())
    if not match:
        sys.exit("AppInfo.swift 里找不到 static let version = \"x.y.z\"")
    return tuple(int(part) for part in match.groups())


def next_version(current, argument):
    major, minor, patch = current
    if argument == "patch":
        return (major, minor, patch + 1)
    if argument == "minor":
        return (major, minor + 1, 0)
    if argument == "major":
        return (major + 1, 0, 0)
    match = re.fullmatch(r"[Vv]?(\d+)\.(\d+)\.(\d+)", argument)
    if not match:
        sys.exit(__doc__)
    return tuple(int(part) for part in match.groups())


def replace_in_file(path, replacements):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    updated = text
    for old, new in replacements:
        updated = updated.replace(old, new)
    if updated != text:
        with open(path, "w", encoding="utf-8") as f:
            f.write(updated)
        return True
    return False


def main():
    argument = sys.argv[1] if len(sys.argv) > 1 else "patch"
    current = read_version()
    old = ".".join(map(str, current))
    if argument == "--show":
        print(old)
        return
    new_tuple = next_version(current, argument)
    if new_tuple <= current:
        sys.exit(f"新版本 {'.'.join(map(str, new_tuple))} 不比当前版本 {old} 新")
    new = ".".join(map(str, new_tuple))

    replace_in_file(APP_INFO, [(f'static let version = "{old}"', f'static let version = "{new}"')])
    changed = ["Sources/TimeNoteApp/AppInfo.swift"]
    if replace_in_file(os.path.join(ROOT, "README.md"), [
        (f"当前版本：**V{old}**", f"当前版本：**V{new}**"),
        (f"dist/TimeNoteV{old}.app", f"dist/TimeNoteV{new}.app"),
        (f"dist/TimeNoteV{old}.zip", f"dist/TimeNoteV{new}.zip"),
    ]):
        changed.append("README.md")
    if replace_in_file(os.path.join(ROOT, "CLAUDE.md"), [(f"当前 V{old}", f"当前 V{new}")]):
        changed.append("CLAUDE.md")

    subprocess.run([sys.executable, os.path.join(ROOT, "scripts", "gen_ios_project.py")], check=True)
    changed.append("iOS/TimeNote.xcodeproj/project.pbxproj")

    print(f"版本号：V{old} → V{new}")
    print("已更新：" + "、".join(changed))


if __name__ == "__main__":
    main()
