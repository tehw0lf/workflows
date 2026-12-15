#!/usr/bin/env bash
# Fails when the version-source blocks between the "version-sources" markers
# differ between the given workflow files. Run from the repository root; without
# arguments it checks the three workflows that carry the block.
set -euo pipefail

BEGIN_MARKER='^[[:space:]]*# >>> version-sources(:|[[:space:]]|$)'
END_MARKER='^[[:space:]]*# <<< version-sources[[:space:]]*$'

FILES=("$@")
if [[ ${#FILES[@]} -eq 0 ]]; then
  FILES=(
    .github/workflows/set-git-tag.yml
    .github/workflows/release-github.yml
    .github/workflows/publish-docker-image.yml
  )
fi

fail() {
  echo "::error file=$1::[Version sources] $2"
  exit 1
}

BLOCKS=$(mktemp -d)
trap 'rm -rf "${BLOCKS}"' EXIT

for i in "${!FILES[@]}"; do
  FILE=${FILES[i]}
  [[ -f "${FILE}" ]] || fail "${FILE}" "file not found"

  mapfile -t BEGINS < <(grep -nE "${BEGIN_MARKER}" "${FILE}" | cut -d: -f1)
  mapfile -t ENDS < <(grep -nE "${END_MARKER}" "${FILE}" | cut -d: -f1)
  [[ ${#BEGINS[@]} -eq 1 ]] || fail "${FILE}" "expected exactly one begin marker, found ${#BEGINS[@]}"
  [[ ${#ENDS[@]} -eq 1 ]] || fail "${FILE}" "expected exactly one end marker, found ${#ENDS[@]}"
  [[ ${BEGINS[0]} -lt ${ENDS[0]} ]] || fail "${FILE}" "the end marker comes before the begin marker"

  awk -v begin="${BEGINS[0]}" -v end="${ENDS[0]}" 'NR > begin && NR < end' "${FILE}" > "${BLOCKS}/${i}"
  [[ -s "${BLOCKS}/${i}" ]] || fail "${FILE}" "the block between the markers is empty"
done

for i in "${!FILES[@]}"; do
  if ! cmp -s "${BLOCKS}/0" "${BLOCKS}/${i}"; then
    diff -u --label "${FILES[0]}" --label "${FILES[i]}" "${BLOCKS}/0" "${BLOCKS}/${i}" || true
    fail "${FILES[i]}" "the version-source block differs from the one in ${FILES[0]}; change all copies alike"
  fi
done

echo "The version-source blocks are identical in: ${FILES[*]}"
