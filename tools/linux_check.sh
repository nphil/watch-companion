#!/bin/sh
# Compiles the app's code that has no screens in it, on Linux, against stand-ins for Apple's frameworks
# (tools/linux-check: only what the app uses, extend them with it). -emit-sil also runs the setup-order and data race
# checks. It finds most mistakes before they cost Mac minutes.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
swiftc=${SWIFTC:-$HOME/toolchains/swift/usr/bin/swiftc}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cd "$out"
module() { name=$1; shift; "$swiftc" -emit-module -module-name "$name" -parse-as-library -I . "$@"; }
module UIKit "$root/tools/linux-check/UIKit.swift"
module CoreBluetooth "$root/tools/linux-check/CoreBluetooth.swift"
module AccessorySetupKit "$root/tools/linux-check/AccessorySetupKit.swift"
source() { name=$1; dir=$2; shift 2; module "$name" -swift-version 6 "$@" $(find "$root/Packages/$dir/Sources/$name" -name '*.swift'); }
source WatchLink WatchLink
source WatchData WatchData
# Each brand's modules.
source GarminLink Garmin -package-name garmin
source GarminFiles Garmin -package-name garmin
echo 'import Foundation
extension URL { static var applicationSupportDirectory: URL { URL(filePath: "/tmp") } }' > linux.swift
"$swiftc" -emit-sil -wmo -o /dev/null -module-name App -swift-version 6 -strict-concurrency=complete -I . linux.swift \
    $(grep -rL '^import SwiftUI' "$root/App" --include='*.swift')
echo "linux_check: ok"
