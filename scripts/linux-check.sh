#!/usr/bin/env bash
# Builds and tests HarborCore (Foundation-only) on Linux, builds the `harbor` developer CLI
# (HarborCLI) and smoke-tests it, and syntax-checks every other Swift file (AppKit/SwiftUI
# can't be type-checked off macOS).
# Usage: scripts/linux-check.sh [--parse-only]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${TMPDIR:-/tmp}/harbor-linux-check-$(echo "$ROOT" | md5sum | cut -c1-8)"
mkdir -p "$WORK/Sources" "$WORK/Tests"
ln -sfn "$ROOT/Sources/HarborCore" "$WORK/Sources/HarborCore"
ln -sfn "$ROOT/Sources/HarborCLI" "$WORK/Sources/HarborCLI"
ln -sfn "$ROOT/Tests/HarborCoreTests" "$WORK/Tests/HarborCoreTests"
cat > "$WORK/Package.swift" <<'PKG'
// swift-tools-version:5.10
import PackageDescription
let package = Package(name: "HarborCoreCheck", targets: [
    .target(name: "HarborCore"),
    .executableTarget(name: "HarborCLI", dependencies: ["HarborCore"]),
    .testTarget(name: "HarborCoreTests", dependencies: ["HarborCore"]),
])
PKG
echo "== Syntax check (all modules)"
fail=0
while IFS= read -r f; do
  if ! out=$(swiftc -parse "$f" 2>&1); then echo "$out"; fail=1; fi
done < <(find "$ROOT/Sources" "$ROOT/Tests" -name '*.swift')
[ $fail -eq 0 ] && echo "syntax OK"
[ "${1:-}" = "--parse-only" ] && exit $fail
echo "== Build + test HarborCore"
cd "$WORK" && swift build 2>&1 | grep -E "error|warning: unre|Compiling|Build complete" | grep -v "^\[" || true
swift test 2>&1 | tail -15
echo "== Build + smoke-test the harbor CLI"
if swift build --product HarborCLI 2>&1 | grep -E "error:" ; then fail=1; else
  CLI="$(swift build --show-bin-path)/HarborCLI"
  SMOKE="$(mktemp -d)"
  if (cd "$SMOKE" && set -e
      "$CLI" new script "Smoke Test" >/dev/null
      "$CLI" new web "Smoke Web" >/dev/null
      "$CLI" new native "Smoke Native" >/dev/null
      "$CLI" validate smoke-test >/dev/null
      "$CLI" validate smoke-web >/dev/null
      "$CLI" run-script smoke-test --tap --support-dir "$SMOKE/data" --no-color | grep -q "value     1"
      "$CLI" run-script smoke-test --drop smoke-test/manifest.json --support-dir "$SMOKE/data" --no-color | grep -q "stderr: dropped 1 file"
      "$CLI" install smoke-test --extensions-dir "$SMOKE/ext" >/dev/null
      test -f "$SMOKE/ext/com.example.smoke-test/widget.sh"
      ! "$CLI" validate smoke-native >/dev/null    # no bundle until build.sh ran
      ! "$CLI" reload com.example.smoke-test 2>/dev/null   # macOS only
  ); then echo "harbor CLI OK"; else echo "harbor CLI smoke test FAILED"; fail=1; fi
  rm -rf "$SMOKE"
fi
exit $fail
