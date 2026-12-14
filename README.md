# gunnar-build-manifest

Local manifest for compiling crDroid for the **OnePlus Nord N20 5G (`gunnar`)**.

## Branches
- `crdroid-13.0` — Android 17 (based on LineageOS `lineage-24.0` device/common/kernel/vendor trees)

## Quick Start (Cloud VM / Fresh Ubuntu)

On a fresh Ubuntu 22.04/24.04 `x86_64` VM (recommended: 16–32 vCPU, 64 GB RAM, 400 GB SSD):

```bash
# Build only:
curl -fsSL https://raw.githubusercontent.com/hw55/gunnar-build-manifest/crdroid-13.0/build.sh | bash

# Build and auto-publish the ROM zip + boot images to GitHub Releases:
curl -fsSL https://raw.githubusercontent.com/hw55/gunnar-build-manifest/crdroid-13.0/build.sh -o build.sh
GH_TOKEN="your_github_token" bash build.sh
```

## Manual Build Usage

1. Initialize crDroid source:
   ```bash
   mkdir -p ~/crdroid && cd ~/crdroid
   repo init -u https://github.com/crdroidandroid/android.git -b 17.0 --git-lfs
   ```

2. Clone this repository directly into `.repo/local_manifests`:
   ```bash
   git clone -b crdroid-13.0 https://github.com/hw55/gunnar-build-manifest.git .repo/local_manifests
   ```

3. Sync trees:
   ```bash
   repo sync -c -j$(nproc --all) --force-sync --no-clone-bundle --no-tags
   ```

4. Build:
   ```bash
   source build/envsetup.sh
   breakfast gunnar
   mka bacon
   ```
