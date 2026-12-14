#!/usr/bin/env bash
# Shallow-clone the pinned libraries. They stay out of git (see .gitignore).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p lib

clone_tag() {
  local dir="$1" repo="$2" tag="$3"
  if [ -d "$dir/.git" ]; then
    echo "already present: $dir"
    return
  fi
  rm -rf "$dir"
  git clone --depth 1 --branch "$tag" "$repo" "$dir"
}

clone_tag lib/forge-std https://github.com/foundry-rs/forge-std.git v1.18.0
clone_tag lib/openzeppelin-contracts https://github.com/OpenZeppelin/openzeppelin-contracts.git v5.0.2
clone_tag lib/openzeppelin-contracts-upgradeable https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable.git v5.0.2
