#!/bin/bash
# User-scoped installation. Keep the previous bundle in the same private staging area.
set -euo pipefail
umask 077
base="$HOME/Applications"
dst="$base/TypeDuo Agent Beta.app"
mkdir -p "$base"
[[ ! -L "$base" && ! -L "$dst" && -O "$base" ]]
version() { plutil -extract CFBundleVersion raw "$1/Contents/Info.plist"; }
verify() {
    [[ -d "$1" && ! -L "$1" ]]
    /usr/bin/codesign --verify --strict --deep -R '=anchor apple generic and identifier "app.typeduo.agent.beta" and certificate leaf[subject.OU] = "'"$TEAM_ID"'"' "$1"
}
: "${TEAM_ID:?Specify expected signing team}"
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]
if [[ -e "$dst" ]]; then
    verify "$dst"
    if pgrep -x TypeDuoBeta >/dev/null; then echo '请先退出 Beta 接收端与客户端'; exit 1; fi
fi
if [[ "$1" == --uninstall ]]; then
    verify "$dst"
    backup=$(mktemp -d "$base/.typeduo-beta-removed.XXXXXXXX")
    mv "$dst" "$backup/previous.app"
    echo "已移出安装位置，恢复副本 $backup/previous.app。配对、回执和文稿未删除。"
    exit
fi
src=$1
verify "$src"
if [[ -e "$dst" ]]; then
    if diff -qr "$dst" "$src" >/dev/null; then echo '当前版本已安装';exit;fi
    [[ "$(version "$src")" -gt "$(version "$dst")" ]] || { echo '版本未递增';exit 1; }
fi
tmp=$(mktemp -d "$base/.typeduo-beta-stage.XXXXXXXX")
ditto "$src" "$tmp/new.app"
verify "$tmp/new.app"
if [[ -e "$dst" ]]; then mv "$dst" "$tmp/previous.app"; fi
if ! mv "$tmp/new.app" "$dst" || ! verify "$dst"; then
    [[ ! -d "$dst" ]] || mv "$dst" "$tmp/failed.app"
    [[ ! -d "$tmp/previous.app" ]] || mv "$tmp/previous.app" "$dst"
    exit 1
fi
if [[ -d "$tmp/previous.app" ]]; then echo "上一版 $tmp/previous.app";else rmdir "$tmp";fi
echo "已安装 Beta $(version "$dst") $dst"
