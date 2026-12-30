#!/bin/zsh
# Copies feedback captured in the app (shake → annotate → save) into ./feedback.
# Usage: scripts/pull-feedback.sh [simulator-udid]   (default: the booted simulator)
# From a real iPhone: Finder › your iPhone › Files › Vavy › Feedback, or share it from the app.
set -euo pipefail
cd "$(dirname "$0")/.."
device="${1:-booted}"
container=$(xcrun simctl get_app_container "$device" com.kevinhoang.Vavy data)
source_dir="$container/Documents/Feedback"
if [[ ! -d "$source_dir" ]]; then
  echo "No feedback saved yet in $device."
  exit 0
fi
mkdir -p feedback
rsync -a "$source_dir/" feedback/
echo "Feedback in ./feedback:"
ls -1 feedback
