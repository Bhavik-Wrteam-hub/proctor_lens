#!/bin/sh
# Fetches the models ML Kit needs on iOS into ios/mlkit_bundles, where the Xcode
# project expects them. Run it once before the first iOS build, and again when
# google_mlkit_* moves to another version of google-mlkit-swiftpm.
set -eu

version=9.0.3
cd "$(dirname "$0")"
mkdir -p mlkit_bundles
cd mlkit_bundles

fetch() {
  curl -fsSLO "https://github.com/d-date/google-mlkit-swiftpm/releases/download/$version/$1.zip"
  echo "$2  $1.zip" | shasum -a 256 -c -
  rm -rf "$1"
  unzip -q "$1.zip"
  rm "$1.zip"
}

fetch GoogleMVFaceDetectorResources.bundle a81acdd21b76228981f6332b0e7f2166e297528d756fb0099d98930d58eb51c3
fetch MLKitObjectDetectionCommonResources.bundle f70c1c8357c6a4a84e9b40d0bfdc1082be06b6b09f99e1ad7a5de4376a9a5990
