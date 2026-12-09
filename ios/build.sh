#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
build=$(mktemp -d "${TMPDIR:-/tmp}/axiom-ios.XXXXXX")
trap 'rm -rf -- "$build"' EXIT

case $# in
  0)
    sdk=iphonesimulator
    destination='generic/platform=iOS Simulator'
    configuration=Debug
    ;;
  1)
    sdk=iphoneos
    destination='generic/platform=iOS'
    configuration=Release
    output=$1
    [[ $output = /* && $output = *.ipa ]] || {
      printf '%s\n' 'Usage: build.sh [/absolute/path/AxiomINT-unsigned.ipa]' >&2
      exit 2
    }
    ;;
  *) exit 2 ;;
esac

build_number="${GITHUB_RUN_NUMBER:-1}.${GITHUB_RUN_ATTEMPT:-1}"
[[ $build_number =~ ^[0-9]+\.[0-9]+$ ]] || exit 2
xcodebuild -version
xcodebuild -project "$root/AxiomINT.xcodeproj" -scheme AxiomINT \
  -configuration "$configuration" -sdk "$sdk" -destination "$destination" \
  -derivedDataPath "$build" CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="$build_number" build

app="$build/Build/Products/$configuration-$sdk/AxiomINT.app"
test -s "$app/AxiomINT"
if [[ $sdk == iphoneos ]]; then
  xcrun lipo "$app/AxiomINT" -verify_arch arm64
  /usr/libexec/PlistBuddy -c 'Print :CFBundleSupportedPlatforms:0' "$app/Info.plist" | grep -Fx iPhoneOS
  mkdir "$build/Payload"
  mv "$app" "$build/Payload/"
  ditto -c -k --keepParent "$build/Payload" "$output"
  unzip -tq "$output"
fi
