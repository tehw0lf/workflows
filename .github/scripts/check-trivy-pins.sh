#!/usr/bin/env bash
# Fails when the Trivy pins in the workflows name different versions, or when
# one of them cannot be read. Run from the repository root.
#
# Three kinds of pin exist:
#   TRIVY_VERSION: "X.Y.Z"               the downloaded binary
#   key: ...-trivy-bin-vX.Y.Z            its cache key
#   uses: aquasecurity/trivy-action@...  the version: "vX.Y.Z" input of the step
#
#   check-trivy-pins.sh [<file>...]      default: .github/workflows/*.yml|*.yaml
set -euo pipefail

if [[ $# -gt 0 ]]; then
  files=("$@")
else
  shopt -s nullglob
  files=(.github/workflows/*.yml .github/workflows/*.yaml)
fi
[[ ${#files[@]} -gt 0 ]] || { echo "::error::[Trivy pins] no workflow files found"; exit 1; }

# prints "<file> <line> <version or ?>" for every pin
pins=$(awk '
  function report(line, text) {
    if (match(text, /[0-9]+\.[0-9]+\.[0-9]+/))
      print FILENAME, line, substr(text, RSTART, RLENGTH)
    else
      print FILENAME, line, "?"
  }
  function close_action() {
    if (action) report(action, "")
    action = 0
  }
  FNR == 1 { if (action) print file, action, "?"; action = 0; file = FILENAME }
  /^[[:space:]]*#/ { next }
  # the next step begins before a version: input was seen
  action && /^[[:space:]]*- / { close_action() }
  action && /^[[:space:]]*version:/ {
    if ($0 ~ /version:[[:space:]]*"?v[0-9]+\.[0-9]+\.[0-9]+"?[[:space:]]*(#.*)?$/) report(FNR, $0)
    else report(FNR, "")
    action = 0
    next
  }
  /uses:[[:space:]]*aquasecurity\/(trivy-action|setup-trivy)@/ { close_action(); action = FNR; next }
  /TRIVY_VERSION:/ { report(FNR, $0); next }
  /^[[:space:]]*key:.*-trivy-/ {
    # renovate.json only tracks keys of the form -trivy-bin-v<version>
    if (sub(/.*-trivy-bin-v/, "")) report(FNR, $0)
    else report(FNR, "")
  }
  END { if (action) print file, action, "?" }
' "${files[@]}")

[[ -n "${pins}" ]] || { echo "::error::[Trivy pins] no Trivy pin found"; exit 1; }

failed=0
while read -r file line version; do
  if [[ "${version}" == "?" ]]; then
    echo "::error file=${file},line=${line}::[Trivy pins] cannot read the Trivy version"
    failed=1
  fi
done <<< "${pins}"

versions=$(awk '$3 != "?" { print $3 }' <<< "${pins}" | sort -u)
if [[ $(grep -c . <<< "${versions}") -gt 1 ]]; then
  while read -r file line version; do
    echo "::error file=${file},line=${line}::[Trivy pins] ${version}; all pins must name the same version"
  done <<< "${pins}"
  failed=1
fi

[[ ${failed} -eq 0 ]] || exit 1
echo "All $(grep -c . <<< "${pins}") Trivy pins name ${versions}"
