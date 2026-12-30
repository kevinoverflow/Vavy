#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -O -module-cache-path "${TMPDIR:-/tmp}/vavy-swift-modules" Vavy/Models/Tone.swift \
    Vavy/Services/Speech/{PitchDetector,ToneAnalysis,ToneModel}.swift \
    scripts/pronunciation/main.swift -o "$work/train"
"$work/train" "$@"
