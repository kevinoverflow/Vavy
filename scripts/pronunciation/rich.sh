#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -O -module-cache-path "${TMPDIR:-/tmp}/vavy-swift-modules" Vavy/Models/Tone.swift \
    Vavy/Services/Speech/{PitchDetector,ToneAnalysis}.swift \
    scripts/pronunciation/rich/{Acoustics,Evaluation,Checks,main}.swift -o "$work/rich"
"$work/rich" "$@"
