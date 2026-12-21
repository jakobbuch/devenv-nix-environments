#!/bin/sh
# Check that the design module's binaries are on PATH and print each with its version line.
# Run inside a devenv shell importing devenvModules.design. `--self-test` runs this with an empty PATH and expects
# exit 1.
set -u

if [ "${1:-}" = "--self-test" ]; then
  if PATH="" /bin/sh "$0"; then
    echo "self-test: check passed with an empty PATH" >&2
    exit 1
  fi
  echo "self-test: ok (check failed with an empty PATH)"
  exit 0
fi

missing=""
for bin in quarto soffice pdftoppm dot; do
  if ! path=$(command -v "$bin"); then
    missing="$missing $bin"
    continue
  fi
  case "$bin" in
    quarto | soffice) flag=--version ;;
    pdftoppm) flag=-v ;;
    dot) flag=-V ;;
  esac
  # pdftoppm and dot print their version on stderr.
  ver=$("$path" "$flag" 2>&1 | head -n 1)
  echo "$bin: $ver"
done

if [ -n "$missing" ]; then
  echo "missing from PATH:$missing" >&2
  exit 1
fi
