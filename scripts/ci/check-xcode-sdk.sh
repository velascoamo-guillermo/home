#!/bin/bash
# Fails when the selected Xcode ships an iOS SDK older than the major App Store Connect requires (ITMS-90725).
set -euo pipefail

MIN_MAJOR="${MIN_IOS_SDK_MAJOR:-27}"

xcodebuild -version
sdk_version="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "iphoneos SDK: ${sdk_version}"

major="${sdk_version%%.*}"
if ! [[ "${major}" =~ ^[0-9]+$ ]] || [ "${major}" -lt "${MIN_MAJOR}" ]; then
  echo "::error::iphoneos SDK ${sdk_version} is below ${MIN_MAJOR}; select Xcode ${MIN_MAJOR}+"
  exit 1
fi
