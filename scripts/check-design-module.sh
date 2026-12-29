#!/bin/sh
# Check that the design module's binaries are on PATH and print each with its version line, and that fontconfig
# lists Roboto.
# Run inside a devenv shell importing devenvModules.design. `--self-test` runs this with an empty PATH and expects
# exit 1.
set -u

if [ "${1:-}" = "--self-test" ]; then
  if out=$(PATH="" /bin/sh "$0" 2>&1); then
    echo "self-test: check passed with an empty PATH" >&2
    exit 1
  fi
  case "$out" in
    *"missing from PATH"*) ;;
    *)
      echo "self-test: check failed for another reason: $out" >&2
      exit 1
      ;;
  esac
  dir=$(mktemp -d) || exit 2
  trap 'rm -rf "$dir"' EXIT
  for bin in quarto soffice pdftoppm dot; do
    printf '#!/bin/sh\necho "cannot start" >&2\nexit 127\n' > "$dir/$bin"
    chmod +x "$dir/$bin"
  done
  if out=$(PATH="$dir:$PATH" /bin/sh "$0" 2>&1); then
    echo "self-test: check passed with programs that cannot start" >&2
    exit 1
  fi
  case "$out" in
    *"cannot start: quarto soffice pdftoppm dot"*) ;;
    *)
      echo "self-test: crashing programs not named: $out" >&2
      exit 1
      ;;
  esac
  echo "self-test: ok (check failed with an empty PATH and with programs that cannot start)"
  exit 0
fi

missing=""
broken=""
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
  if ! out=$("$path" "$flag" 2>&1); then
    broken="$broken $bin"
  fi
  printf '%s\n' "$out" | {
    IFS= read -r ver
    echo "$bin: $ver"
  }
done

if [ -n "$missing" ]; then
  echo "missing from PATH:$missing" >&2
  exit 1
fi
if [ -n "$broken" ]; then
  echo "cannot start:$broken" >&2
  exit 1
fi

# Roboto must be visible to fontconfig (the module's FONTCONFIG_FILE), not only installed.
roboto=$(fc-list : family 2>/dev/null | grep -ci roboto)
if [ "${roboto:-0}" -eq 0 ]; then
  echo "fontconfig lists no Roboto (FONTCONFIG_FILE=${FONTCONFIG_FILE:-unset})" >&2
  exit 1
fi
echo "roboto: $roboto fontconfig families"
