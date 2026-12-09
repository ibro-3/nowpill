#!/usr/bin/env bash
# Builds release assets for the current version into dist/.
#
#   tool/build_release.sh              # quality gates + signed APKs + checksums
#   tool/build_release.sh --with-linux # also package the Linux bundle locally
#   tool/build_release.sh --skip-tests # skip codegen/analyze/tests (repackaging)
#
# The Linux release tarball is normally produced by the tag workflow on Ubuntu
# (see .github/workflows/release.yml) for a broader glibc baseline.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

with_linux=0
skip_tests=0
for arg in "$@"; do
  case "$arg" in
    --with-linux) with_linux=1 ;;
    --skip-tests) skip_tests=1 ;;
    -h|--help)
      sed -n '2,8p' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

version_line="$(grep -m1 '^version:' pubspec.yaml)"
full_version="${version_line#*:}"
full_version="${full_version//[[:space:]]/}"
version="${full_version%%+*}"
build_number="${full_version##*+}"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Working tree is not clean; commit or stash before building." >&2
  exit 1
fi

echo "==> NowPill $full_version"

if [[ $skip_tests -eq 0 ]]; then
  echo "==> Codegen + quality gates"
  dart run build_runner build
  dart format --output=none --set-exit-if-changed lib test integration_test test_driver
  flutter analyze
  flutter test
fi

dist="$ROOT/dist"
rm -rf "$dist"
mkdir -p "$dist"

echo "==> Checking manifest intent schemes"
python3 - <<'PY'
import re
import sys

manifest = open("android/app/src/main/AndroidManifest.xml").read()
for block in re.findall(r"<intent>.*?</intent>", manifest, re.S):
    schemes = re.findall(r'android:scheme="[^"]+"', block)
    if len(schemes) > 1:
        sys.exit(f"Manifest intent declares more than one data scheme: {schemes}")
PY

# Release signing must come from android/key.properties (gitignored). Refuse
# to silently emit debug-signed artifacts: Play rejects those and the
# in-app updater verifies the NowPill upload key.
if [[ ! -f "$ROOT/android/key.properties" ]]; then
  echo "android/key.properties not found; refusing to build unsigned-for-release artifacts." >&2
  echo "Copy android/key.properties.example to android/key.properties and set your upload-keystore credentials." >&2
  exit 1
fi

echo "==> Building signed APKs (github flavor)"
flutter build apk --release --flavor github
flutter build apk --release --split-per-abi --flavor github

apk_dir="$ROOT/build/app/outputs/flutter-apk"
assets=(
  "nowpill-$version-universal.apk"
  "nowpill-$version-arm64-v8a.apk"
  "nowpill-$version-armeabi-v7a.apk"
)
# Flutter names split APKs app-<abi>-<flavor>-release.apk (the universal one
# has no ABI segment): app-arm64-v8a-github-release.apk.
cp "$apk_dir/app-github-release.apk" "$dist/${assets[0]}"
cp "$apk_dir/app-arm64-v8a-github-release.apk" "$dist/${assets[1]}"
cp "$apk_dir/app-armeabi-v7a-github-release.apk" "$dist/${assets[2]}"

echo "==> Verifying signatures and versions"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
build_tools="$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -1)"
if [[ -z "$build_tools" ]]; then
  echo "No Android build-tools found under $sdk; cannot verify APKs." >&2
  exit 1
fi
apksigner="$build_tools/apksigner"
aapt2="$build_tools/aapt2"
for asset in "${assets[@]}"; do
  apk="$dist/$asset"
  certs="$("$apksigner" verify --print-certs "$apk" 2>/dev/null)"
  if ! grep -q 'CN=NowPill' <<<"$certs"; then
    echo "$asset is not signed with the NowPill upload key:" >&2
    echo "$certs" >&2
    exit 1
  fi
  badging="$("$aapt2" dump badging "$apk" 2>/dev/null | sed -n '1p')"
  echo "  $asset: $badging"
  # Flutter adds a per-ABI offset to the versionCode of split APKs
  # (1000 armeabi-v7a, 2000 arm64-v8a, 4000 x86_64).
  base_code=$((10#$build_number))
  code_ok=0
  for code in "$base_code" "$((base_code + 1000))" "$((base_code + 2000))" "$((base_code + 4000))"; do
    if grep -q "versionCode='$code'" <<<"$badging"; then code_ok=1; break; fi
  done
  if [[ $code_ok -ne 1 ]]; then
    echo "Unexpected versionCode in $asset: $badging" >&2
    exit 1
  fi
  grep -q "versionName='$version'" <<<"$badging"
  "$apksigner" verify "$apk" >/dev/null 2>&1
done

# Google Play requires an Android App Bundle (.aab) for new apps/updates.
# `play` flavor: no GitHub self-updater, no REQUEST_INSTALL_PACKAGES.
echo "==> Building signed Android App Bundle (Google Play, play flavor)"
flutter build appbundle --release --flavor play
aab="$ROOT/build/app/outputs/bundle/playRelease/app-play-release.aab"
aab_asset="nowpill-$version.aab"
cp "$aab" "$dist/$aab_asset"
aab_certs="$(keytool -printcert -jarfile "$aab" 2>/dev/null)"
if ! grep -q 'CN=NowPill' <<<"$aab_certs"; then
  echo "$aab_asset is not signed with the NowPill upload key:" >&2
  echo "$aab_certs" >&2
  exit 1
fi
# 16 KB memory-page readiness (Android 15+ / Play, enforced 2027-02-01).
zipalign="$build_tools/zipalign"
if [[ -x "$zipalign" ]]; then
  "$zipalign" -c -P 16 -v 4 "$aab" >/dev/null
  echo "  16 KB zip alignment verified"
fi
assets+=("$aab_asset")

if [[ $with_linux -eq 1 ]]; then
  echo "==> Building Linux bundle"
  flutter build linux --release
  stage="$(mktemp -d)"
  trap 'rm -rf "$stage"' EXIT
  mkdir -p "$stage/nowpill-$version-linux-x64"
  cp -a "$ROOT/build/linux/x64/release/bundle/." "$stage/nowpill-$version-linux-x64/"
  tar -czf "$dist/nowpill-$version-linux-x64.tar.gz" \
    -C "$stage" "nowpill-$version-linux-x64"
  assets+=("nowpill-$version-linux-x64.tar.gz")
  rm -rf "$stage"
  trap - EXIT
fi

echo "==> Writing checksums"
(
  cd "$dist"
  sha256sum "${assets[@]}" >SHA256SUMS
  sha256sum "${assets[@]:0:3}" >SHA256SUMS-android
  if [[ $with_linux -eq 1 ]]; then
    sha256sum "nowpill-$version-linux-x64.tar.gz" >SHA256SUMS-linux
  fi
)

echo
echo "Release assets in $dist:"
ls -lh "$dist"
cat "$dist/SHA256SUMS"
