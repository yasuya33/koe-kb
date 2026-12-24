set -euo pipefail
xcodebuild build -project azooKey.xcodeproj -scheme MainApp -sdk iphonesimulator -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -xcconfig Config/Store.xcconfig -derivedDataPath build/DD \
  ARCHS=$(uname -m) ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- \
  KOE_ADMOB_BANNER_ID=ca-app-pub-3940256099942544/2435281174 > build.log 2>&1 || true
grep -E "error:|\*\* BUILD" build.log | sort -u | head -40
grep -q "BUILD SUCCEEDED" build.log
APP=build/DD/Build/Products/Debug-iphonesimulator/azooKey.app
RT=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*' | sort -V | tail -1)
echo "runtime $RT"
run() { # tag device-type
  local t=$1 UD
  UD=$(xcrun simctl create "edge-$t" "$2" "$RT")
  xcrun simctl boot $UD; xcrun simctl bootstatus $UD >/dev/null
  xcrun simctl status_bar $UD override --time 9:41 --batteryState charged --batteryLevel 100
  xcrun simctl install $UD "$APP"
  shot() {
    local n=$1 m=$2; shift 2
    xcrun simctl ui $UD appearance $m
    xcrun simctl terminate $UD com.koestyle 2>/dev/null || true
    xcrun simctl launch $UD com.koestyle -AppleLanguages "(ja)" -AppleLocale ja_JP "$@" >/dev/null
    sleep 7
    xcrun simctl io $UD screenshot diag-out/$t-$n.png 2>/dev/null
    sips -Z 1300 diag-out/$t-$n.png >/dev/null
  }
  shot warm light; sleep 8
  for m in light dark; do
    shot home-$m $m; shot scroll-$m $m -diagScroll 1; shot rec-$m $m -diagRec 1
    shot hist-$m $m -diagPage 1; shot select-$m $m -diagPage 1 -diagSelect 1; shot detail-$m $m -diagPage 1 -diagDetail 1
  done
  xcrun simctl ui $UD appearance light
  xcrun simctl terminate $UD com.koestyle || true
  xcrun simctl launch $UD com.koestyle -AppleLanguages "(ja)" -diagSwipe 1
  xcrun simctl io $UD recordVideo --codec h264 -f diag-out/$t-swipe.mp4 & local R=$!
  sleep 12; kill -INT $R; wait $R || true
  xcrun simctl shutdown $UD
}
rm -f diag-out/*.png
run 16 "iPhone 16"
run se "iPhone SE (3rd generation)"
