#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
build=$(mktemp -d "${TMPDIR:-/tmp}/axiom-ios.XXXXXX")
trap 'rm -rf -- "$build"' EXIT
xcodebuild -version
xcodebuild -project "$root/AxiomINT.xcodeproj" -scheme AxiomINT \
  -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$build" CODE_SIGNING_ALLOWED=NO build
test -s "$build/Build/Products/Debug-iphonesimulator/AxiomINT.app/AxiomINT"
