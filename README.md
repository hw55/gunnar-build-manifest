# gunnar-build-manifest

Local manifest for compiling crDroid for the **OnePlus Nord N20 5G (`gunnar`)**.

## Branches
- `crdroid-13.0` — Android 17 (based on LineageOS `lineage-24.0` device/common/kernel/vendor trees)

## Build Usage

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
