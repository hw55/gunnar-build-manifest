#!/usr/bin/env bash
# Self-contained build script for crDroid 13 (Android 17) on OnePlus Nord N20 5G (gunnar).
# Designed for a fresh Ubuntu 22.04 / 24.04 x86_64 cloud VM (recommended: 16-32 vCPU, 64 GB RAM, 400 GB SSD).
#
# Usage:
#   # Build only:
#   bash build.sh
#
#   # Build and auto-upload ROM zip + images to GitHub Releases:
#   GH_TOKEN="ghp_..." bash build.sh
#
# Optional env overrides:
#   WORK_DIR=~/crdroid
#   MANIFEST_REPO=hw55/gunnar-build-manifest
#   MANIFEST_BRANCH=crdroid-13.0
#   CRDROID_BRANCH=17.0
#   SYNC_JOBS=$(nproc --all)
#   BUILD_TYPE=userdebug
#   SHALLOW_SYNC=1          # 1 = --depth=1 (saves ~80GB+ on ephemeral VMs)
#   AUTO_SWAP=1             # 1 = auto-create 32G swapfile if RAM < 32G
#   CCACHE_SIZE=50G
#   UPLOAD_RELEASE=auto     # auto (if GH_TOKEN/gh auth present), 1, or 0

set -eo pipefail

WORK_DIR="${WORK_DIR:-$HOME/crdroid}"
MANIFEST_REPO="${MANIFEST_REPO:-hw55/gunnar-build-manifest}"
MANIFEST_BRANCH="${MANIFEST_BRANCH:-crdroid-13.0}"
CRDROID_BRANCH="${CRDROID_BRANCH:-17.0}"
DEVICE="gunnar"
SYNC_JOBS="${SYNC_JOBS:-$(nproc --all)}"
SHALLOW_SYNC="${SHALLOW_SYNC:-1}"
AUTO_SWAP="${AUTO_SWAP:-1}"
CCACHE_SIZE="${CCACHE_SIZE:-50G}"
UPLOAD_RELEASE="${UPLOAD_RELEASE:-auto}"

log() { printf '\n==> %s\n' "$*"; }

# 1. Preflight checks
if [ "$(uname -m)" != "x86_64" ]; then
  echo "Error: AOSP/crDroid builds require an x86_64 Linux host (detected: $(uname -m))."
  exit 1
fi

mkdir -p "$WORK_DIR"
AVAIL_GB=$(df -BG --output=avail "$WORK_DIR" | tail -n1 | tr -dc '0-9')
log "Host: $(nproc --all) vCPUs, $(free -g | awk '/^Mem:/{print $2}') GB RAM, ${AVAIL_GB} GB free on $WORK_DIR"
if [ "$AVAIL_GB" -lt 280 ]; then
  echo "Warning: Less than 280 GB free (${AVAIL_GB} GB). A full crDroid 13 build typically needs 300-350 GB."
fi

# Auto-add swap if RAM < 32 GB and swap < 24 GB
TOTAL_RAM_GB=$(free -g | awk '/^Mem:/{print $2}')
TOTAL_SWAP_GB=$(free -g | awk '/^Swap:/{print $2}')
if [ "$AUTO_SWAP" = "1" ] && [ "$TOTAL_RAM_GB" -lt 32 ] && [ "$TOTAL_SWAP_GB" -lt 24 ]; then
  if [ "$AVAIL_GB" -ge 330 ]; then
    log "RAM is ${TOTAL_RAM_GB} GB (<32 GB). Creating 32 GB swapfile at /swapfile..."
    sudo fallocate -l 32G /swapfile
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile
  else
    echo "Warning: RAM is ${TOTAL_RAM_GB} GB and disk is too tight to auto-create 32 GB swap. Build may OOM."
  fi
fi

# 2. Install build dependencies (Ubuntu / Debian)
if command -v apt-get >/dev/null 2>&1; then
  log "Installing build dependencies..."
  export DEBIAN_FRONTEND=noninteractive
  sudo apt-get update -y
  sudo apt-get install -y \
    bc bison build-essential ccache curl flex g++-multilib gcc-multilib \
    git git-lfs gnupg gperf imagemagick lib32readline-dev lib32z1-dev \
    libelf-dev liblz4-tool libsdl1.2-dev libssl-dev libxml2 libxml2-utils \
    lzop pngcrush python-is-python3 rsync schedtool squashfs-tools \
    unzip xsltproc zip zlib1g-dev

  # Ubuntu 22.04 has libncurses5; Ubuntu 24.04+ has libncurses6
  sudo apt-get install -y libncurses6 2>/dev/null || sudo apt-get install -y libncurses5 2>/dev/null || true

  # Install GitHub CLI if missing and release upload may be used
  if ! command -v gh >/dev/null 2>&1 && [ "$UPLOAD_RELEASE" != "0" ]; then
    log "Installing GitHub CLI (gh)..."
    sudo mkdir -p -m 755 /etc/apt/keyrings
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
    sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
    sudo apt-get update -y && sudo apt-get install -y gh
  fi
fi

# 3. Install repo tool if missing
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"
if ! command -v repo >/dev/null 2>&1; then
  log "Installing repo tool to ~/.local/bin/repo..."
  curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "$HOME/.local/bin/repo"
  chmod +x "$HOME/.local/bin/repo"
fi

# 4. Ensure git identity exists (required by repo init)
if ! git config --global user.name >/dev/null 2>&1; then
  git config --global user.name "crDroid Builder"
fi
if ! git config --global user.email >/dev/null 2>&1; then
  git config --global user.email "builder@localhost"
fi
git config --global color.ui false
git lfs install >/dev/null 2>&1 || true

# 5. Configure ccache
export USE_CCACHE=1
export CCACHE_EXEC="$(command -v ccache)"
export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
ccache -M "$CCACHE_SIZE" >/dev/null 2>&1 || true

# 6. Initialize & sync crDroid + gunnar local manifest
cd "$WORK_DIR"
if [ ! -d ".repo/manifests" ]; then
  log "Initializing crDroid $CRDROID_BRANCH repo..."
  INIT_ARGS=(-u https://github.com/crdroidandroid/android.git -b "$CRDROID_BRANCH" --git-lfs)
  if [ "$SHALLOW_SYNC" = "1" ]; then
    INIT_ARGS+=(--depth=1)
  fi
  repo init "${INIT_ARGS[@]}"
fi

if [ -d ".repo/local_manifests/.git" ]; then
  log "Updating local manifest ($MANIFEST_REPO @ $MANIFEST_BRANCH)..."
  git -C .repo/local_manifests fetch origin "$MANIFEST_BRANCH"
  git -C .repo/local_manifests checkout "$MANIFEST_BRANCH"
  git -C .repo/local_manifests reset --hard "origin/$MANIFEST_BRANCH"
else
  log "Cloning local manifest ($MANIFEST_REPO @ $MANIFEST_BRANCH)..."
  rm -rf .repo/local_manifests
  git clone -b "$MANIFEST_BRANCH" "https://github.com/$MANIFEST_REPO.git" .repo/local_manifests
fi

log "Syncing source trees (jobs=$SYNC_JOBS)..."
repo sync -c -j"$SYNC_JOBS" --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune

# 7. Build crDroid for gunnar
log "Starting build for $DEVICE..."
# Android's envsetup.sh is not safe with `set -u`
set +u
# shellcheck source=/dev/null
source build/envsetup.sh
breakfast "$DEVICE"
mka bacon

# 8. Collect build artifacts
OUT_DIR="$WORK_DIR/out/target/product/$DEVICE"
ROM_ZIP=$(ls -1t "$OUT_DIR"/crDroidAndroid-*.zip 2>/dev/null | head -n1 || true)

if [ -z "$ROM_ZIP" ]; then
  echo "Error: Build finished but no crDroidAndroid-*.zip was found in $OUT_DIR"
  exit 1
fi

log "Build succeeded! Output: $ROM_ZIP"
ARTIFACTS=("$ROM_ZIP")
for extra in \
  "${ROM_ZIP}.sha256sum" \
  "$OUT_DIR/boot.img" \
  "$OUT_DIR/dtbo.img" \
  "$OUT_DIR/vendor_boot.img" \
  "$OUT_DIR/recovery.img"; do
  if [ -f "$extra" ]; then
    ARTIFACTS+=("$extra")
  fi
done

# Generate sha256sum if crDroid didn't already create one
if [ ! -f "${ROM_ZIP}.sha256sum" ]; then
  (cd "$OUT_DIR" && sha256sum "$(basename "$ROM_ZIP")" > "${ROM_ZIP}.sha256sum")
  ARTIFACTS+=("${ROM_ZIP}.sha256sum")
fi

# 9. Upload to GitHub Releases if authenticated
SHOULD_UPLOAD=0
if [ "$UPLOAD_RELEASE" = "1" ]; then
  SHOULD_UPLOAD=1
elif [ "$UPLOAD_RELEASE" = "auto" ]; then
  if [ -n "${GH_TOKEN:-}" ] || (command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1); then
    SHOULD_UPLOAD=1
  fi
fi

if [ "$SHOULD_UPLOAD" = "1" ]; then
  TAG="${DEVICE}-${MANIFEST_BRANCH}-$(date -u +%Y%m%d-%H%M)"
  TITLE="crDroid 13 ($DEVICE) — $(date -u +%Y-%m-%d)"
  log "Uploading ${#ARTIFACTS[@]} artifact(s) to GitHub Release $TAG on $MANIFEST_REPO..."
  gh release create "$TAG" "${ARTIFACTS[@]}" \
    --repo "$MANIFEST_REPO" \
    --title "$TITLE" \
    --notes "Automated build of crDroid ($CRDROID_BRANCH) for OnePlus Nord N20 5G (\`$DEVICE\`) using \`$MANIFEST_REPO@$MANIFEST_BRANCH\`."
  log "Release published: https://github.com/$MANIFEST_REPO/releases/tag/$TAG"
else
  log "Skipping GitHub Release upload (no GH_TOKEN / gh auth). Artifacts ready at:"
  printf '  %s\n' "${ARTIFACTS[@]}"
fi
