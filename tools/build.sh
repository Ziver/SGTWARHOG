#!/usr/bin/env bash
# Builds all three images and build/merged-binary.bin. The Linux and macOS
# counterpart of build.ps1.
set -euo pipefail

die() { printf 'build.sh: %s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'HELP'
Usage: tools/build.sh [options]
  -b, --board ws28|ws35   Target board. Default: ws28, the 2.8-inch one.
  -f, --flash             Flash after building. Needs --port.
  -p, --port PORT         Serial port of the board, such as /dev/ttyACM0.
  -i, --idf-path DIR      ESP-IDF v5.5.5. Default: .tools/esp-idf, then $IDF_PATH.
  -h, --help              Show this help.
HELP
}

board=ws28 flash=false port='' idf=''
while [ $# -gt 0 ]; do
    case "$1" in
        -b|--board|-p|--port|-i|--idf-path)
            [ $# -ge 2 ] || die "$1 needs a value."
            case "$1" in
                -b|--board) board=$2 ;;
                -p|--port) port=$2 ;;
                *) idf=$2 ;;
            esac
            shift 2 ;;
        -f|--flash) flash=true; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "Unknown option: $1" ;;
    esac
done
case "$board" in ws28|ws35) ;; *) die "Board is '$board'. Use ws28 or ws35." ;; esac
if $flash; then
    [ -n "$port" ] || die '--flash needs an explicit --port for the confirmed C5 board.'
    [ -e "$port" ] || die "$port isn't there. Is the board plugged in?"
    [ -r "$port" ] && [ -w "$port" ] || die "No permission to use $port. See 'From source (Linux, macOS)' in MANUAL.md."
elif [ -n "$port" ]; then
    die '--port only matters with --flash.'
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if [ -z "$idf" ]; then
    idf=$root/.tools/esp-idf
    [ -f "$idf/export.sh" ] || idf=${IDF_PATH:-$idf}
fi
[ -f "$idf/export.sh" ] || die 'ESP-IDF not found. Run tools/setup.sh, or pass --idf-path.'
idf=$(cd "$idf" && pwd)

# export.sh is written for interactive shells, not for -e and -u. It can return 0
# after a failure, but only a success sets ESP_IDF_VERSION.
unset ESP_IDF_VERSION
set +eu
# shellcheck disable=SC1091
. "$idf/export.sh"
set -eu
[ -n "${ESP_IDF_VERSION:-}" ] || die 'ESP-IDF activation failed. See the message above; running tools/setup.sh again often fixes it.'

cd "$root"
revision() { git rev-parse --verify HEAD 2>/dev/null || true; }
clean() {
    local changes
    changes=$(git status --porcelain 2>/dev/null) && [ -z "$changes" ]
}
receipt=build/build-receipt.json
# Either IDF step can replace binaries before it fails.
rm -f "$receipt"
before=$(revision)
clean_source=true
clean || clean_source=false
python "$idf/tools/idf.py" "-DWARHOG_BOARD=$board" build
python "$idf/tools/idf.py" merge-bin
after=$(revision)
clean || clean_source=false
[ -n "$after" ] && [ "$before" = "$after" ] || clean_source=false
python - "$receipt" "$after" "$clean_source" "$(git -C "$idf" describe --tags --always)" <<'PY'
import json, sys
path, revision, clean, idf = sys.argv[1:]
with open(path, "w", encoding="utf-8") as out:
    json.dump({"revision": revision or None, "clean_source": clean == "true", "idf": idf}, out, indent=2)
    out.write("\n")
PY
if $flash; then
    python "$idf/tools/idf.py" -p "$port" flash
else
    printf '\nBuilt for %s: %s\n' "$board" "$root/build/merged-binary.bin"
fi
