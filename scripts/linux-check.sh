#!/usr/bin/env bash
# Builds and tests HarborCore (Foundation-only) on Linux, and syntax-checks every
# other Swift file (AppKit/SwiftUI can't be type-checked off macOS).
# Usage: scripts/linux-check.sh [--parse-only]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${TMPDIR:-/tmp}/harbor-linux-check-$(echo "$ROOT" | md5sum | cut -c1-8)"
mkdir -p "$WORK/Sources" "$WORK/Tests"
ln -sfn "$ROOT/Sources/HarborCore" "$WORK/Sources/HarborCore"
ln -sfn "$ROOT/Tests/HarborCoreTests" "$WORK/Tests/HarborCoreTests"
cat > "$WORK/Package.swift" <<'PKG'
// swift-tools-version:5.10
import PackageDescription
let package = Package(name: "HarborCoreCheck", targets: [
    .target(name: "HarborCore"),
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
exit $fail
