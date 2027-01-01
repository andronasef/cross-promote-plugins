#!/bin/sh
# Checks which events leave the plugin. Needs Godot 4 and Python 3: sh godot/tests/run.sh [path to godot]
cd "$(dirname "$0")" || exit 1
dir=$(mktemp -d)
cp ../cross_promote.gd test_events.gd "$dir"
printf 'config_version=5\n[application]\nconfig/name="cross_promote_test"\n' > "$dir/project.godot"
"${1:-/Applications/Godot.app/Contents/MacOS/Godot}" --headless --path "$dir" --script res://test_events.gd
code=$?
rm -rf "$dir"
exit $code
