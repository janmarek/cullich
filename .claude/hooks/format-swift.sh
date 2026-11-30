#!/bin/bash
# PostToolUse hook: formats the Swift file Claude just edited with swift-format (part of the
# Swift toolchain, configured by .swift-format). Never blocks; scripts/check.sh lints the rest.
file=$(jq -r '.tool_input.file_path // empty')

case "$file" in
    "$CLAUDE_PROJECT_DIR"/*.swift) swift format -i "$file" >/dev/null 2>&1 ;;
esac
exit 0
