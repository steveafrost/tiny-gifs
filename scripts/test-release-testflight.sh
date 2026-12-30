#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
release_script="$root/scripts/release-testflight.sh"

if [[ $# -gt 1 || (${1:-} != "" && ${1:-} != "--structural-only") ]]; then
  echo "Usage: scripts/test-release-testflight.sh [--structural-only]" >&2
  exit 64
fi
mode="${1:-}"

if [[ ! -x "$release_script" ]]; then
  echo "missing executable release-testflight.sh" >&2
  exit 1
fi

# Keep CI-safe structural checks independent from this Mac's Keychain.
grep -Fq 'Print :NSExtension:NSExtensionAttributes:RequestsOpenAccess' "$release_script"
grep -Fq 'PlugIns/messages.appex/Info.plist' "$release_script"
grep -Fq 'PlugIns/TinyGIFsKeyboard.appex/Info.plist' "$release_script"
grep -Fq 'Print :ITSAppUsesNonExemptEncryption' "$release_script"

grep -Fq 'asc builds upload' "$release_script"
grep -Fq 'Set :destination export' "$release_script"
if grep -Fq 'testFlightInternalTestingOnly' "$release_script"; then
  echo "release script must not claim an unsupported internal-only export restriction" >&2
  exit 1
fi

# A TestFlight release must never silently proceed without a KLIPY key.
if KLIPY_API_KEY='' TINY_GIFS_KLIPY_KEYCHAIN_SERVICE='missing-test-key' "$release_script" 23 --validate; then
  echo "release validation unexpectedly accepted a missing KLIPY key" >&2
  exit 1
fi

# Review-pending, internal-testing and all-NO must never package a public build.
for release_mode in --archive --upload; do
  for flags in \
    'KLIPY_REVIEW_PENDING=YES KLIPY_MEDIA_PROCESSING_APPROVED=NO KLIPY_INTERNAL_TESTING=NO' \
    'KLIPY_REVIEW_PENDING=NO KLIPY_MEDIA_PROCESSING_APPROVED=NO KLIPY_INTERNAL_TESTING=YES' \
    'KLIPY_REVIEW_PENDING=YES KLIPY_MEDIA_PROCESSING_APPROVED=NO KLIPY_INTERNAL_TESTING=YES' \
    'KLIPY_REVIEW_PENDING=NO KLIPY_MEDIA_PROCESSING_APPROVED=NO KLIPY_INTERNAL_TESTING=NO'; do
    output="$(env KLIPY_API_KEY='' TINY_GIFS_KLIPY_KEYCHAIN_SERVICE='missing-test-key' \
      KLIPY_REVIEW_PENDING="$(echo "$flags" | sed -n 's/.*KLIPY_REVIEW_PENDING=\([A-Z]*\).*/\1/p')" \
      KLIPY_MEDIA_PROCESSING_APPROVED="$(echo "$flags" | sed -n 's/.*KLIPY_MEDIA_PROCESSING_APPROVED=\([A-Z]*\).*/\1/p')" \
      KLIPY_INTERNAL_TESTING="$(echo "$flags" | sed -n 's/.*KLIPY_INTERNAL_TESTING=\([A-Z]*\).*/\1/p')" \
      "$release_script" 23 "$release_mode" 2>&1 || true)"
    if [[ "$output" != *"do not grant approval or authorize packaging"* ]]; then
      echo "release packaging was not blocked for missing media-processing approval: $release_mode $flags" >&2
      exit 1
    fi
  done
done

# Written approval must pass the flag gate and reach the key requirement.
for flags in \
  'KLIPY_MEDIA_PROCESSING_APPROVED=YES KLIPY_INTERNAL_TESTING=NO KLIPY_REVIEW_PENDING=NO' \
  'KLIPY_MEDIA_PROCESSING_APPROVED=YES KLIPY_INTERNAL_TESTING=YES KLIPY_REVIEW_PENDING=YES'; do
  output="$(env KLIPY_API_KEY='' TINY_GIFS_KLIPY_KEYCHAIN_SERVICE='missing-test-key' \
    KLIPY_REVIEW_PENDING="$(echo "$flags" | sed -n 's/.*KLIPY_REVIEW_PENDING=\([A-Z]*\).*/\1/p')" \
    KLIPY_MEDIA_PROCESSING_APPROVED="$(echo "$flags" | sed -n 's/.*KLIPY_MEDIA_PROCESSING_APPROVED=\([A-Z]*\).*/\1/p')" \
    KLIPY_INTERNAL_TESTING="$(echo "$flags" | sed -n 's/.*KLIPY_INTERNAL_TESTING=\([A-Z]*\).*/\1/p')" \
    "$release_script" 23 --archive 2>&1 || true)"
  if [[ "$output" == *"Blocked: public archive/upload"* ]]; then
    echo "release packaging rejected written approval: $flags" >&2
    exit 1
  fi
  if [[ "$output" != *"A KLIPY key is required."* ]]; then
    echo "release packaging did not reach the key requirement after written approval: $output" >&2
    exit 1
  fi
done

if [[ "$mode" == "--structural-only" ]]; then
  echo "release TestFlight structural checks passed"
  exit 0
fi

# Validate the real release path using an environment key or Keychain item
# at the version currently configured for every app/extension target, without
# printing or persisting the secret.
current_build="$(/usr/bin/grep -m1 -E 'CURRENT_PROJECT_VERSION = [0-9]+;' "$root/ios/TinyGIFs.xcodeproj/project.pbxproj" | /usr/bin/grep -Eo '[0-9]+')"
test -n "$current_build"
"$release_script" "$current_build" --validate

echo "release TestFlight preflight passed"
