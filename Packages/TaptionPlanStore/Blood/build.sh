#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=${1:?외장 작업 디렉터리 필요}
mkdir -p "$out"
export BLOOD_DB="$out/store" BLOOD_JOBS=2
cp -R Route "$out/src"
cd "$out/src"
blood --version | rg '^blood 0\.0\.29 '
blood check
blood lint
blood test
for slice in ios-arm64 ios-sim-arm64; do
  mkdir -p "$out/$slice" "$out/$slice/include/PlanRoute"
  blood build --release --offline --target "$slice" --emit staticlib --rt-prefix planroute --emit-header "$out/$slice/include/PlanRoute/PlanRoute.h" -o "$out/$slice/libPlanRoute.a"
  echo 'module PlanRoute { header "PlanRoute.h" export * }' > "$out/$slice/include/PlanRoute/module.modulemap"
done
xcodebuild -create-xcframework \
  -library "$out/ios-arm64/libPlanRoute.a" -headers "$out/ios-arm64/include" \
  -library "$out/ios-sim-arm64/libPlanRoute.a" -headers "$out/ios-sim-arm64/include" \
  -output "$out/PlanRoute.xcframework"
