# List the recipes
default:
    @just --list

# Build the app, move it to ~/Applications, and restart it if it was running
install:
    scripts/build.sh

# Test the log parser and history
check:
    swift run core-checks

# Save pictures of the panel and the history window, in light and dark, to build/previews
preview:
    #!/bin/bash
    set -euo pipefail
    swift build --product BigBrother
    app="$(swift build --show-bin-path)/BigBrother"
    mkdir -p build/previews
    for view in panel history; do
        "$app" "--render-$view" "build/previews/$view-light.png"
        "$app" "--render-$view" "build/previews/$view-dark.png" --dark
    done
    echo "Saved in build/previews"

# Build the camera probe, which counts frames to check that blocking works
probe:
    scripts/build-probe.sh

# Remove the app and its helper; add --history to delete the history too
uninstall *flags:
    scripts/uninstall.sh {{flags}}
