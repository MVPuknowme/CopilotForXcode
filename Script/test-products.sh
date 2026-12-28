#!/bin/bash
# Build without signing or installing anything. Keep an independent result per run.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]] || ! command -v xcodebuild >/dev/null; then
    echo "Native product tests require macOS and Xcode." >&2
    exit 1
fi
mkdir -p build
results=$(mktemp -d "$PWD/build/product-tests.XXXXXX")
echo "Test output: $results"
derived="$PWD/build/ProductDerivedData"
common=(
    -workspace 'Copilot for Xcode.xcworkspace'
    -configuration Debug -destination 'platform=macOS'
    -derivedDataPath "$derived" -disableAutomaticPackageResolution
    -skipMacroValidation -quiet CODE_SIGNING_ALLOWED=NO
)
xcodebuild -version
python3 Script/verify-products.py
xcodebuild "${common[@]}" -scheme 'Copilot for Xcode' -testPlan TestPlan build-for-testing
xcodebuild "${common[@]}" -scheme SandboxedClientTester build
python3 Script/verify-products.py --products "$derived/Build/Products/Debug"
npm --prefix Server test
xcodebuild "${common[@]}" -scheme 'Copilot for Xcode' -testPlan TestPlan \
    -resultBundlePath "$results/TestPlan.xcresult" test-without-building
xcrun xcresulttool get test-results summary --path "$results/TestPlan.xcresult" > "$results/summary.json"
python3 - "$results/summary.json" <<'PY'
import json, sys
with open(sys.argv[1]) as file:
    summary = json.load(file)
print("XCTest:", summary["passedTests"], "passed,", summary["failedTests"], "failed,",
      summary["skippedTests"], "skipped")
if not summary["passedTests"] or summary["failedTests"]:
    sys.exit("Expected at least one passing test and zero failures")
PY
