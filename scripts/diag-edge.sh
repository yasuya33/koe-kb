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
UD=$(xcrun simctl create edge "iPhone 16" "$RT")
xcrun simctl boot $UD; xcrun simctl bootstatus $UD
xcrun simctl status_bar $UD override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl install $UD "$APP"
shot() { # name mode args...
  local n=$1 m=$2; shift 2
  xcrun simctl ui $UD appearance $m
  xcrun simctl terminate $UD com.koestyle 2>/dev/null || true
  xcrun simctl launch $UD com.koestyle -AppleLanguages "(ja)" -AppleLocale ja_JP "$@"
  sleep 9
  xcrun simctl io $UD screenshot diag-out/$n.png
  sips -Z 1000 diag-out/$n.png >/dev/null
}
shot warm light; sleep 10
for v in ${VARIANTS:-0 1 2 3 4 5}; do
  shot v$v-home light -diagEdge $v
  shot v$v-scroll light -diagEdge $v -diagScroll 1
  shot v$v-hist light -diagEdge $v -diagPage 1
done
shot v0-home-dark dark; shot v2-home-dark dark -diagEdge 2
