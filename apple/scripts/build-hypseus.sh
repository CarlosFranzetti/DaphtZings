#!/usr/bin/env bash
# Builds Hypseus Singe (arm64) and installs it to ~/DaphtZings/bin/hypseus. Safe to re-run.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPLE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$APPLE_DIR/.build-hypseus"
DEST_DIR="${DAPHTZINGS_HOME:-$HOME/DaphtZings}/bin"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This script builds the macOS binary and must run on a Mac." >&2
  exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew is required: https://brew.sh" >&2
  exit 1
fi

PACKAGES=(cmake autoconf automake pkg-config sdl3 sdl3_ttf sdl3_image sdl3_mixer libtool libvorbis libogg libzip)
MISSING=()
for pkg in "${PACKAGES[@]}"; do
  if ! brew list --formula "$pkg" >/dev/null 2>&1; then
    MISSING+=("$pkg")
  fi
done
if (( ${#MISSING[@]} > 0 )); then
  echo "Installing: ${MISSING[*]}"
  brew install "${MISSING[@]}"
else
  echo "All Homebrew dependencies are installed."
fi

if [[ -d "$SRC_DIR/.git" ]]; then
  echo "Updating hypseus-singe..."
  git -C "$SRC_DIR" fetch --depth 1 origin
  git -C "$SRC_DIR" reset --hard origin/HEAD
else
  echo "Cloning hypseus-singe..."
  rm -rf "$SRC_DIR"
  git clone --depth 1 https://github.com/DirtBagXon/hypseus-singe.git "$SRC_DIR"
fi

mkdir -p "$SRC_DIR/build"
cd "$SRC_DIR/build"
# Note: don't pass CMAKE_OSX_ARCHITECTURES. Hypseus's TargetArch.cmake rejects "arm64";
# a plain configure on Apple Silicon already builds a native arm64 binary.
rm -f CMakeCache.txt
cmake ../src -DCMAKE_BUILD_TYPE=Release
make -j"$(sysctl -n hw.ncpu)"

BIN="$(find "$SRC_DIR/build" -maxdepth 2 -type f -name hypseus -perm -u+x | head -n 1)"
if [[ -z "$BIN" ]]; then
  echo "Build finished but no 'hypseus' binary was found." >&2
  exit 1
fi

mkdir -p "$DEST_DIR"
cp -f "$BIN" "$DEST_DIR/hypseus"
chmod +x "$DEST_DIR/hypseus"
echo "Installed: $DEST_DIR/hypseus"
file "$DEST_DIR/hypseus"
