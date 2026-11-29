# Build, test, format and lint commands (ADR-0012, ADR-0017). Run `just` to list them.

# ADR-0012: identifiers reach xcodebuild as "$1", never through {{…}},
# which would hand a raw identifier's backticks to the shell.
set positional-arguments

# ADR-0006: every xcodebuild that resolves packages passes
# -onlyUsePackageVersionsFromResolvedFile, so builds use the committed pins.

simulator := "platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2"
derived_data := justfile_directory() / ".build/DerivedData"
result_bundle := justfile_directory() / ".build/TestResults.xcresult"
swift_paths := "BikeComponents BikeComponentsKit/Sources BikeComponentsKit/Tests BikeComponentsKit/Package.swift"

default:
    @just --list

# Rewrite the Swift files with SwiftFormat (ADR-0017). Run before committing.
format:
    swiftformat {{swift_paths}}

# Check format, lint and the app target's build settings without changing files (ADR-0017).
lint:
    swiftformat {{swift_paths}} --lint
    swiftlint lint --strict --quiet {{swift_paths}}
    @just _check-target-settings

# ADR-0013: every app target setting lives in Config/BikeComponents.xcconfig,
# so each configuration of the target reports "(no build settings)".
[private]
_check-target-settings:
    #!/usr/bin/env bash
    set -euo pipefail
    listing=$(xcrun xcodeproj setting list --project BikeComponents.xcodeproj --target BikeComponents)
    configurations=$(grep -c '^  \[' <<< "$listing" || true)
    empty=$(grep -c '^    (no build settings)$' <<< "$listing" || true)
    if [ "$configurations" -eq 0 ]; then
        echo "error: found no configurations in the output of xcrun xcodeproj setting list (has its format changed?)" >&2
        echo "$listing" >&2
        exit 1
    fi
    if [ "$configurations" -ne "$empty" ]; then
        echo "error: the BikeComponents target has build settings; move them into Config/BikeComponents.xcconfig (ADR-0013)" >&2
        echo "$listing" >&2
        exit 1
    fi

# Build the app for the iOS Simulator.
build:
    xcodebuild build -project BikeComponents.xcodeproj -scheme BikeComponents -destination "{{simulator}}" -derivedDataPath "{{derived_data}}" -onlyUsePackageVersionsFromResolvedFile -quiet

# Redraw the Debug configuration's blueprint app icon from AppIcon.icon (ADR-0021).
# Run after any change to AppIcon.icon, and commit both.
debug-icon:
    blueprint BikeComponents/AppIcon.icon --output BikeComponents/AppIconDebug.icon --badge DEBUG --no-open

# Run every test in BikeComponentsKit on the iOS Simulator.
test:
    @just _run-tests

# Run one test, suite or target, e.g. just test-only 'BikeComponentsCoreTests/`Source errors`'
test-only identifier:
    @just _run-tests "-only-testing:$1"

[private]
_run-tests *filter:
    #!/usr/bin/env bash
    set -euo pipefail
    cd BikeComponentsKit
    rm -rf "{{result_bundle}}"
    rm -f "{{derived_data}}"/Build/Products/*.xctestrun
    xcodebuild build-for-testing -scheme BikeComponentsKit -destination "{{simulator}}" -derivedDataPath "{{derived_data}}" -onlyUsePackageVersionsFromResolvedFile -quiet
    xctestrun=$(ls "{{derived_data}}"/Build/Products/*.xctestrun)
    # ADR-0007: Core Data's concurrency assertions are on in every test process.
    targets=$(plutil -extract TestConfigurations.0.TestTargets raw "$xctestrun")
    for ((i = 0; i < targets; i++)); do
        arguments=":TestConfigurations:0:TestTargets:$i:CommandLineArguments"
        /usr/libexec/PlistBuddy -c "Add $arguments: string -com.apple.CoreData.ConcurrencyDebug" -c "Add $arguments: string 1" "$xctestrun"
    done
    xcodebuild test-without-building -xctestrun "$xctestrun" -destination "{{simulator}}" -resultBundlePath "{{result_bundle}}" -quiet "$@"
    # ADR-0012: a filter that matches nothing passes in xcodebuild, so fail on zero tests.
    count=$(xcrun xcresulttool get test-results summary --path "{{result_bundle}}" | plutil -extract totalTestCount raw -)
    if [ "$count" -eq 0 ]; then
        echo "error: no tests ran${1:+ for $1}" >&2
        exit 1
    fi
    echo "$count tests ran"
