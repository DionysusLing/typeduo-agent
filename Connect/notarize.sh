#!/bin/bash
# Resume after signing, using the exact signed disk. Only final passes get SHA256SUMS.
set -euo pipefail
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the existing notarytool keychain profile}"
cd "$(dirname "$1")"
dmg=$(basename "$1")
[[ "$dmg" =~ ^TypeDuo\ Connect-[0-9]+\.dmg$ && ! -L "$dmg" && -f "$dmg" ]]
test ! -e SHA256SUMS
codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and identifier "app.typeduo.connect.disk"' "$dmg"
if [[ ! -e notary.json ]]; then
  test "$(shasum -a 256 "$dmg")" = "$(cat SIGNED-SHA256)"
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json >notary.json
fi
test "$(plutil -extract status raw notary.json)" = Accepted
if ! xcrun stapler validate "$dmg" >/dev/null 2>&1; then
  test "$(shasum -a 256 "$dmg")" = "$(cat SIGNED-SHA256)"
  xcrun stapler staple "$dmg"
fi
xcrun stapler validate "$dmg"
spctl --assess -vv --type open --context context:primary-signature "$dmg"
mount=$(mktemp -d "$PWD/mount.XXXXXX")
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg"
trap 'hdiutil detach "$mount" && rmdir "$mount"' EXIT
app="$mount/TypeDuo Connect.app"
codesign --verify --deep --strict --all-architectures "$app"
spctl --assess -vv --type execute "$app"
shasum -a 256 "$dmg" > SHA256SUMS
