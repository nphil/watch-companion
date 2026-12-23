#!/bin/sh
# Compiles the app's code that has no screens in it, on Linux, against stand-ins for Apple's frameworks
# (tools/linux-check: only what the app uses, extend them with it). -emit-sil also runs the setup-order and data race
# checks. It finds most mistakes before they cost Mac minutes.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
swiftc=${SWIFTC:-$HOME/toolchains/swift/usr/bin/swiftc}
swift=${swiftc%c}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cd "$out"
module() { name=$1; shift; "$swiftc" -emit-module -module-name "$name" -parse-as-library -I . "$@"; }
module UIKit "$root/tools/linux-check/UIKit.swift"
for framework in BackgroundTasks CoreBluetooth Security UserNotifications; do
    module $framework "$root/tools/linux-check/$framework.swift"
done
# The neutral packages, built as they are (with their database and crypto libraries).
"$swift" build --build-system native --package-path "$root/Packages/AppCore" --scratch-path "$out/packages" \
    > build.log 2>&1 || { cat build.log; exit 1; }
set -- -I . -I "$out/packages/debug/Modules"
for map in "$out"/packages/checkouts/*/Sources/C*/include/module.modulemap \
    "$out"/packages/checkouts/GRDB.swift/Sources/GRDBSQLite/module.modulemap; do
    set -- "$@" -Xcc -fmodule-map-file="$map"
done
# What the screens show, and each brand's modules.
modules=$*
source() { name=$1; dir=$2; shift 2; module "$name" -swift-version 6 $modules "$@" $(find "$root/Packages/$dir/Sources/$name" -name '*.swift'); }
source ScreenData ScreenData
source GarminLink Garmin -package-name garmin
source GarminFiles Garmin -package-name garmin
echo 'import Foundation
extension URL { static var applicationSupportDirectory: URL { URL(filePath: "/tmp") } }' > linux.swift
# shellcheck disable=SC2086
"$swiftc" -emit-sil -wmo -o /dev/null -module-name App -swift-version 6 -strict-concurrency=complete $modules linux.swift \
    $(grep -rL '^import SwiftUI' "$root/App" --include='*.swift')
echo "linux_check: ok"
