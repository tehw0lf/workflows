#!/usr/bin/env bash
# Fails when the blocks between the "<block>" markers differ between the given
# workflow files. Run from the repository root.
#
#   check-version-sources.sh <block> <file> <file>...   checks one block
#   check-version-sources.sh                            checks all blocks:
#     version-sources  in set-git-tag.yml, release-github.yml, publish-docker-image.yml
#     tag-prefix       in set-git-tag.yml, release-github.yml
#     tag-name         in set-git-tag.yml, release-github.yml
set -euo pipefail

fail() {
  echo "::error file=$1::[Version sources] $2"
  exit 1
}

BLOCKS=$(mktemp -d)
trap 'rm -rf "${BLOCKS}"' EXIT

check_block() {
  local name=$1
  shift
  local files=("$@")
  [[ "${name}" =~ ^[a-z][a-z-]*$ ]] || fail "${0}" "invalid block name '${name}'"
  [[ ${#files[@]} -ge 2 ]] || fail "${0}" "usage: $0 <block> <file> <file>..."

  local begin_marker="^[[:space:]]*# >>> ${name}(:|[[:space:]]|\$)"
  local end_marker="^[[:space:]]*# <<< ${name}[[:space:]]*\$"
  local i file
  local -a begins ends

  rm -f "${BLOCKS}"/*
  for i in "${!files[@]}"; do
    file=${files[i]}
    [[ -f "${file}" ]] || fail "${file}" "file not found"

    mapfile -t begins < <(grep -nE "${begin_marker}" "${file}" | cut -d: -f1)
    mapfile -t ends < <(grep -nE "${end_marker}" "${file}" | cut -d: -f1)
    [[ ${#begins[@]} -eq 1 ]] || fail "${file}" "${name}: expected exactly one begin marker, found ${#begins[@]}"
    [[ ${#ends[@]} -eq 1 ]] || fail "${file}" "${name}: expected exactly one end marker, found ${#ends[@]}"
    [[ ${begins[0]} -lt ${ends[0]} ]] || fail "${file}" "${name}: the end marker comes before the begin marker"

    awk -v begin="${begins[0]}" -v end="${ends[0]}" 'NR > begin && NR < end' "${file}" > "${BLOCKS}/${i}"
    [[ -s "${BLOCKS}/${i}" ]] || fail "${file}" "${name}: the block between the markers is empty"
  done

  for i in "${!files[@]}"; do
    if ! cmp -s "${BLOCKS}/0" "${BLOCKS}/${i}"; then
      diff -u --label "${files[0]}" --label "${files[i]}" "${BLOCKS}/0" "${BLOCKS}/${i}" || true
      fail "${files[i]}" "the ${name} block differs from the one in ${files[0]}; change all copies alike"
    fi
  done

  echo "The ${name} blocks are identical in: ${files[*]}"
}

if [[ $# -gt 0 ]]; then
  check_block "$@"
else
  check_block version-sources \
    .github/workflows/set-git-tag.yml \
    .github/workflows/release-github.yml \
    .github/workflows/publish-docker-image.yml
  check_block tag-prefix \
    .github/workflows/set-git-tag.yml \
    .github/workflows/release-github.yml
  check_block tag-name \
    .github/workflows/set-git-tag.yml \
    .github/workflows/release-github.yml
fi
