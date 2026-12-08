#!/bin/bash
# Git pre-commit hook: formats the staged Swift files with swift format and stages the result.
# Files that also have unstaged changes are left alone, so those changes don't slip into the commit.
# Install once with: ln -s ../../scripts/pre-commit.sh .git/hooks/pre-commit
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

git diff --cached --name-only --diff-filter=ACMR -z -- '*.swift' | while IFS= read -r -d '' file; do
    if [ -n "$(git diff --name-only -- "$file")" ]; then
        echo "pre-commit: $file has unstaged changes, not formatting it" >&2
        continue
    fi
    swift format -i "$file"
    git add -- "$file"
done
