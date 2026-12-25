#!/bin/sh
# Compiles the app's code that has no screens and no App Intents in it, on Linux, against stand-ins for Apple's frameworks
# (tools/linux-check: only what the app uses, extend them with it). -emit-sil also runs the setup-order and data race
# checks. It finds most mistakes before they cost Mac minutes. BUILD names a folder that keeps the packages' build for the
# next run, which then takes seconds.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
swiftc=${SWIFTC:-$HOME/toolchains/swift/usr/bin/swiftc}
swift=${swiftc%c}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
build=${BUILD:-$out/packages}
cd "$out"
module() { name=$1; shift; "$swiftc" -emit-module -module-name "$name" -parse-as-library -I . "$@"; }
module UIKit "$root/tools/linux-check/UIKit.swift"
module ImageIO -I . "$root/tools/linux-check/ImageIO.swift"
for framework in SwiftUI ActivityKit AlarmKit AVFAudio BackgroundTasks CoreBluetooth CoreHaptics CoreLocation MapKit EventKit FoundationModels HealthKit JavaScriptCore MetricKit Security UserNotifications WidgetKit; do
    module $framework "$root/tools/linux-check/$framework.swift"
done
# The neutral packages, built as they are (with their database and crypto libraries).
"$swift" build --build-system native --package-path "$root/Packages/AppCore" --scratch-path "$build" \
    > build.log 2>&1 || { cat build.log; exit 1; }
set -- -I . -I "$build/debug/Modules"
for map in "$build"/checkouts/*/Sources/C*/include/module.modulemap \
    "$build"/checkouts/GRDB.swift/Sources/GRDBSQLite/module.modulemap "$root/Packages/Zip/Sources/CZlib/module.modulemap"; do
    set -- "$@" -Xcc -fmodule-map-file="$map"
done
# What the screens show, and each brand's modules.
modules=$*
source() { name=$1; dir=$2; shift 2; module "$name" -swift-version 6 $modules "$@" $(find "$root/Packages/$dir/Sources/$name" -name '*.swift'); }
source Diagnostics Diagnostics
source ScreenData ScreenData
source Glance Glance
source Faces Faces
source GarminLink Garmin -package-name garmin
source GarminFiles Garmin -package-name garmin
source GarminHistory Garmin -package-name garmin
echo 'import Foundation
extension URL { static var applicationSupportDirectory: URL { URL(filePath: "/tmp") }
    static var cachesDirectory: URL { URL(filePath: "/tmp") }
    static var documentsDirectory: URL { URL(filePath: "/tmp") }
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {} }
class NSFileCoordinator { struct ReadingOptions: OptionSet { let rawValue: Int; static let forUploading = ReadingOptions(rawValue: 8) }
    func coordinate(readingItemAt url: URL, options: ReadingOptions, error: inout NSError?, byAccessor read: (URL) -> Void) {} }
extension URLResourceKey { static var addedToDirectoryDateKey: URLResourceKey { .creationDateKey } }
extension URLResourceValues { var addedToDirectoryDate: Date? { creationDate } }' > linux.swift
# shellcheck disable=SC2086
"$swiftc" -emit-sil -wmo -o /dev/null -module-name App -swift-version 6 -strict-concurrency=complete $modules linux.swift \
    $(grep -rLE '^import (SwiftUI|AppIntents)' "$root/App" "$root/Widgets/Shared" --include='*.swift')
echo "linux_check: ok"
