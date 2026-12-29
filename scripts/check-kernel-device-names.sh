#!/usr/bin/env bash
# Flag kernel block-device names (nvme0n1, /dev/sdd): they reorder across boots. kernel-name-ok
# Exempt a line by adding `kernel-name-ok` (markdown: `<!-- kernel-name-ok -->`).
# Usage: check-kernel-device-names.sh FILE... | check-kernel-device-names.sh --all (every tracked file)
set -uo pipefail
# Paths never checked (ERE, repo-relative): single source, applies to FILE... and --all.
# Override with KERNEL_NAMES_EXCLUDE_RE; the default matches nothing.
readonly EXCLUDE_RE="${KERNEL_NAMES_EXCLUDE_RE:-^\$}"

# --self-test: each case is a one-line file.
if [ "${1:-}" = --self-test ] && [ "$#" -eq 1 ]; then
  self="$(realpath "${BASH_SOURCE[0]}")"
  dir=$(mktemp -d) || exit 2
  trap 'rm -rf "$dir"' EXIT
  cd "$dir" || exit 2
  fails=0
  dev="/dev/sd" # kernel-name-ok
  dev="${dev}b"
  # expect <exit> <file> <output pattern>
  expect() {
    local out rc
    out=$(bash "$self" "$2" 2>&1 < /dev/null)
    rc=$?
    if [ "$rc" -ne "$1" ] || ! [[ $out == *"$3"* ]]; then
      echo "FAIL $2: want exit $1 with '$3', got exit $rc: $out"
      fails=$((fails + 1))
    fi
  }
  printf '%s\n' "$dev" > plain.md
  printf 'gr\374n %s\n' "$dev" > latin1.md
  printf '%s\n' "$dev" > 'x|y&z.md'
  printf '%s\n' "$dev" > -dash.md
  printf '%s kernel-name-ok\n' "$dev" > exempt.md
  printf 'nothing\n' > clean.md
  cp plain.md unreadable.md
  chmod 000 unreadable.md
  expect 1 plain.md 'plain.md:1: kernel block-device name'
  LC_ALL=C.UTF-8 expect 1 latin1.md 'latin1.md:1:'
  expect 1 'x|y&z.md' 'x|y&z.md:1:'
  expect 1 -dash.md '-dash.md:1:'
  expect 0 exempt.md ''
  expect 0 clean.md ''
  [ -r unreadable.md ] || expect 1 unreadable.md 'unreadable.md'
  if [ "$fails" -ne 0 ]; then
    echo "self-test FAILED ($fails failures)"
    exit 1
  fi
  echo "self-test PASSED"
  exit 0
fi

# --all: check every tracked file (run by hand; the hook passes file names).
if [ "${1:-}" = --all ] && [ "$#" -eq 1 ]; then
  cd "$(git rev-parse --show-toplevel)" || exit 2
  all=()
  while IFS= read -r -d '' f; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    [[ $f =~ $EXCLUDE_RE ]] && continue
    [ ! -r "$f" ] || LC_ALL=C grep -Iq . <"$f" || continue  # text files only
    all+=("$f")
  done < <(git ls-files -z)
  set -- "${all[@]}"
fi
readonly RE='\bnvme[0-9]+n[0-9]+(p[0-9]+)?\b|/dev/sd[a-z]+[0-9]*\b'
status=0
for file in "$@"; do
  [ -f "$file" ] || continue
  [[ $file =~ $EXCLUDE_RE ]] && continue
  # -a: a non-UTF-8 byte must not turn the file binary and hide the line (prek passes text files only). Content comes
  # in on stdin and the name never enters a program, so no file name can break the call.
  rc=0
  # A failed redirect exits 1, which would read as "no match".
  [ -r "$file" ] || rc=2
  [ "$rc" -ne 0 ] || out=$(grep -naE -e "$RE" <"$file") || rc=$?
  if [ "$rc" -gt 1 ]; then
    echo "$file: could not be checked for kernel block-device names"
    status=1
    continue
  fi
  [ "$rc" -eq 0 ] || continue
  while IFS= read -r line; do
    [[ $line == *kernel-name-ok* ]] && continue
    echo "$file:${line%%:*}: kernel block-device name; use /dev/disk/by-id or the model"
    status=1
  done <<<"$out"
done
exit "$status"
