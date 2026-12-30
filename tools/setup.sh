#!/usr/bin/env bash
# Downloads ESP-IDF v5.5.5 into .tools/esp-idf and installs its esp32c5 toolchain.
# Safe to run again: it picks up where an interrupted run stopped.
set -euo pipefail

version=v5.5.5
die() { printf 'setup.sh: %s\n' "$*" >&2; exit 1; }

case "${1:-}" in
    '') ;;
    -h|--help) echo 'Usage: tools/setup.sh   (installs ESP-IDF into .tools/esp-idf)'; exit 0 ;;
    *) die "Unknown option: $1" ;;
esac

missing=''
for tool in git python3 cmake ninja; do
    command -v "$tool" >/dev/null || missing="$missing $tool"
done
if command -v python3 >/dev/null && ! python3 -c 'import ensurepip, venv' 2>/dev/null; then
    missing="$missing python3-venv"
fi
if [ -n "$missing" ]; then
    printf 'setup.sh: missing:%s\n' "$missing" >&2
    cat >&2 <<'HINT'
Debian, Ubuntu, Mint:
  sudo apt install git wget flex bison gperf python3 python3-pip python3-venv cmake ninja-build ccache libffi-dev libssl-dev dfu-util libusb-1.0-0
Fedora:
  sudo dnf install git wget flex bison gperf python3 python3-pip cmake ninja-build ccache dfu-util libusb1
Arch:
  sudo pacman -S --needed git wget flex bison gperf python python-pip cmake ninja ccache dfu-util libusb
macOS (Homebrew):
  brew install cmake ninja dfu-util python3
HINT
    exit 1
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
idf=$root/.tools/esp-idf
if [ -e "$idf" ]; then
    # A folder without its own repository would answer with this project's tags.
    [ -e "$idf/.git" ] || die "$idf exists but isn't an ESP-IDF clone. Move it away and run this again."
    found=$(git -C "$idf" describe --tags --always 2>/dev/null || true)
    [ "$found" = "$version" ] || die "$idf holds ${found:-an unfinished clone}, not $version. Delete it and run this again."
    git -C "$idf" submodule update --init --recursive --depth 1
else
    mkdir -p "$root/.tools"
    git clone --depth 1 --branch "$version" --recursive --shallow-submodules \
        https://github.com/espressif/esp-idf.git "$idf"
fi
"$idf/install.sh" esp32c5
printf '\nReady. Build with: tools/build.sh\n'
