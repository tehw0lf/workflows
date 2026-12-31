#!/usr/bin/env bash
# Fails when a run: script in a workflow contains ${{. GitHub expands the
# expression before the shell runs, so the value becomes script text; values
# reach a script through env: instead. Run from the repository root.
#
# A script is the text on the run: line and all following lines that are blank
# or indented deeper than the run key, so block scalars (|, >) and plain text
# continued on further lines are covered. A shell comment inside a script
# counts, because GitHub expands it too. A run: mapping that starts with
# shell: or working-directory: (defaults.run) is not a script.
#
# Not read: flow style ({ run: ... }), a quoted "run": key and YAML aliases.
#
#   check-run-expressions.sh [<file>...]  default: .github/workflows/*.yml|*.yaml
set -euo pipefail

if [[ $# -gt 0 ]]; then
  files=("$@")
else
  shopt -s nullglob
  files=(.github/workflows/*.yml .github/workflows/*.yaml)
fi
[[ ${#files[@]} -gt 0 ]] || { echo "::error::[Run expressions] no workflow files found"; exit 1; }

# prints "found <file> <line>" for every script line with an expression, then
# "scripts <number of run: scripts read>"
result=$(awk '
  function check() {
    if (index($0, "${{")) print "found", FILENAME, FNR
  }
  FNR == 1 { inside = 0; pending = 0 }
  { sub(/\r$/, ""); match($0, /^ */); indent = RLENGTH; blank = ($0 ~ /^[[:space:]]*$/) }
  # the line after a run: key without a value decides what it holds
  pending {
    if (blank || $0 ~ /^[[:space:]]*#/) next
    pending = 0
    if (indent > column && $0 !~ /^[[:space:]]*(shell|working-directory):/) {
      scripts++
      inside = 1
    }
  }
  inside {
    if (blank || indent > column) { check(); next }
    inside = 0
  }
  /^[[:space:]]*(-[[:space:]]+)?run:([[:space:]]|$)/ {
    column = index($0, "run:") - 1
    value = substr($0, column + 5)
    sub(/^[[:space:]]+/, "", value)
    if (value == "" || value ~ /^#/) { pending = 1; next }
    scripts++
    inside = 1
    check()
  }
  END { print "scripts", scripts + 0 }
' "${files[@]}")

if [[ $(awk '$1 == "scripts" { print $2 }' <<< "${result}") -eq 0 ]]; then
  echo "::error::[Run expressions] no run: script found"
  exit 1
fi

failed=0
while read -r kind file line; do
  [[ "${kind}" == "found" ]] || continue
  echo "::error file=${file},line=${line}::[Run expressions] \${{ in a run: script; pass the value through env:"
  failed=1
done <<< "${result}"

[[ ${failed} -eq 0 ]] || exit 1
echo "No expression in $(awk '$1 == "scripts" { print $2 }' <<< "${result}") run: scripts"
