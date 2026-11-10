#!/bin/zsh
# 发布到 GitHub：推送 main → 创建 Release vX.Y.Z → 上传安装包 dist/TimeNoteVX.Y.Z.zip
# 版本号读取 Sources/TimeNoteApp/AppInfo.swift（用 scripts/bump_version.py 更新）。
# 使用钥匙串里已保存的 GitHub 登录（git push 时保存的令牌），令牌不会显示或写入任何文件。
#
# 用法：zsh scripts/publish_release.sh 发布说明.md
set -u
cd "${0:A:h:h}"

REPO="${TIMENOTE_REPO:-zbitextn-svg/TimeNote}"
NOTES="${1:-}"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/TimeNoteApp/AppInfo.swift)"
TAG="v$VERSION"
NAME="TimeNoteV$VERSION"
ZIP="dist/$NAME.zip"
APP="dist/$NAME.app"

fail() { echo "❌ $1"; exit 1; }

echo "== 1/5 检查（版本 V$VERSION）"
[[ -n "$VERSION" ]] || fail "无法从 AppInfo.swift 读取版本号"
[[ -n "$NOTES" && -f "$NOTES" ]] || fail "请提供发布说明文件：zsh scripts/publish_release.sh 发布说明.md"
[[ "$(git branch --show-current)" == "main" ]] || fail "当前不在 main 分支"
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || { git status --short; fail "有未提交的改动"; }
[[ -f "$ZIP" ]] || fail "找不到安装包 $ZIP，请先运行 zsh scripts/package_app.sh"
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null)"
[[ "$BUNDLE_VERSION" == "$VERSION" ]] || fail "安装包版本是 '$BUNDLE_VERSION'，不是 $VERSION"
(( $(stat -f %m "$ZIP") >= $(git log -1 --format=%ct) )) || fail "安装包比最新提交旧，请重新打包"
echo "安装包：$ZIP（$(du -h "$ZIP" | cut -f1)）"
echo "将发布的提交：$(git log --oneline -1)"

echo "== 2/5 推送 main 到 GitHub"
git push origin main || fail "推送失败"
HEAD_SHA="$(git rev-parse HEAD)"
[[ "$(git ls-remote origin refs/heads/main | cut -f1)" == "$HEAD_SHA" ]] || fail "推送后远端 main 与本地不一致"
echo "已推送：$HEAD_SHA"

echo "== 3/5 读取 GitHub 登录"
TOKEN="$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill 2>/dev/null | sed -n 's/^password=//p')"
[[ -n "$TOKEN" ]] || fail "钥匙串中没有可用的 GitHub 令牌（请先用 git push 登录一次）"
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" "$@"; }

CODE="$(api -o /dev/null -w '%{http_code}' "https://api.github.com/repos/$REPO/releases/tags/$TAG")"
[[ "$CODE" == "404" ]] || { unset TOKEN; fail "已存在 $TAG 的发布（HTTP $CODE），为避免重复已停止；请先用 bump_version.py 更新版本号"; }

echo "== 4/5 创建发布 $TAG"
PAYLOAD="$(python3 -c '
import json, sys
print(json.dumps({
  "tag_name": sys.argv[1], "target_commitish": sys.argv[2],
  "name": sys.argv[4], "body": open(sys.argv[3], encoding="utf-8").read(),
  "draft": False, "prerelease": False}))' "$TAG" "$HEAD_SHA" "$NOTES" "TimeNote V$VERSION")"
RESP="$(api -X POST "https://api.github.com/repos/$REPO/releases" -d "$PAYLOAD")"
RELEASE_ID="$(printf '%s' "$RESP" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))' 2>/dev/null)"
HTML_URL="$(printf '%s' "$RESP" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("html_url",""))' 2>/dev/null)"
if [[ -z "$RELEASE_ID" ]]; then
  unset TOKEN
  echo "$RESP" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("GitHub 返回：", d.get("message"), d.get("errors",""))' 2>/dev/null
  fail "创建发布失败（令牌可能缺少 repo / Contents 写权限）"
fi
echo "已创建：$HTML_URL"

echo "== 5/5 上传安装包"
UP="$(api -X POST -H "Content-Type: application/zip" --data-binary @"$ZIP" \
  "https://uploads.github.com/repos/$REPO/releases/$RELEASE_ID/assets?name=$NAME.zip")"
unset TOKEN
ASSET_URL="$(printf '%s' "$UP" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("browser_download_url",""))' 2>/dev/null)"
[[ -n "$ASSET_URL" ]] || fail "安装包上传失败；发布已创建，可在网页上手动上传：$HTML_URL"
echo "下载地址：$ASSET_URL"
echo "✅ 发布完成：$HTML_URL"
