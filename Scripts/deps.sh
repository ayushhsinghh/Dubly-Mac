#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -m)" == arm64 ]] || { echo "This build targets Apple silicon."; exit 1; }
mkdir -p Vendor
if [[ ! -f Vendor/ort.tgz ]]; then
  curl -fLsS https://github.com/microsoft/onnxruntime/releases/download/v1.22.0/onnxruntime-osx-arm64-1.22.0.tgz -o Vendor/ort.tgz.part
  mv Vendor/ort.tgz.part Vendor/ort.tgz
fi
echo 'cab6dcbd77e7ec775390e7b73a8939d45fec3379b017c7cb74f5b204c1a1cc07  Vendor/ort.tgz' | shasum -a 256 -c -
echo 'e77603ac0c23dac3227dd2d7135b3a585cbee2679048aecfa886657d3ae1b534  Resources/gtcrn_simple.onnx' | shasum -a 256 -c -
if [[ ! -f Vendor/onnxruntime-osx-arm64-1.22.0/lib/libonnxruntime.dylib ]]; then tar -xzf Vendor/ort.tgz -C Vendor; fi
