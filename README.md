# Unraid Share & Folder Setup

Automated scripts for creating a structured, permission-hardened folder hierarchy on Unraid across a four-tier storage layout (`array`, `cache`, `appdata_nvme`, and `scratch_ssd`).

## Section 1: Unraid Base Shares (`create_main_shares.sh`)

Reads `unraid_folderlist.txt` and builds the main system, media, appdata, download, and transcode shares under their appropriate storage tiers.

### What it does
* **Tier detection & automatic fallback:** Checks which storage pools are mounted and falls back cleanly if a pool is not yet installed:
  * `appdata_nvme` → `/mnt/appdata_nvme` → `/mnt/cache` → `/mnt/user`
  * `scratch_ssd` → `/mnt/scratch_ssd` → `/mnt/cache` → `/mnt/user`
  * `cache` → `/mnt/cache` → `/mnt/user`
  * `array` → `/mnt/user`
* **Accident-proof permissions (`0555` parent lock):** Automatically detects parent directories and locks them to `0555` so nested folders cannot be accidentally deleted or renamed, while keeping leaf folders writable at `0775` (or `1777` for `tmp`).
* **Docker-safe exception:** Keeps `/mnt/user/appdata` unlocked (`0775`) so new containers can create their own config subfolders.
* **Safe to re-run:** Temporarily unlocks existing locked parents before applying updates, then re-locks them at the end.

### Files
* `create_main_shares.sh` — Main deployment and permission script.
* `unraid_folderlist.txt` — CSV definition of all base shares, target tiers, owners (`nobody:users`), and permissions.

### Run directly from GitHub
```bash
mkdir -p /tmp/unraid_setup && cd /tmp/unraid_setup && \
curl -fsSL -o unraid_folderlist.txt "https://raw.githubusercontent.com/ahuacate/unraid/main/common/unraid_folderlist.txt" && \
curl -fsSL -o create_main_shares.sh "https://raw.githubusercontent.com/ahuacate/unraid/main/create_main_shares.sh" && \
bash create_main_shares.sh && \
cd ~ && rm -rf /tmp/unraid_setup
```
## Section 2: Unraid Share Cleanup Script

Wipes all top-level Unraid shares listed in `unraid_folderlist.txt` along with their corresponding configuration files on the USB boot flash drive. Designed for resetting a test or clean machine before re-running the share creation script.

> **Warning:** Permanently deletes all matching share folders, their contents, and their Unraid `.cfg` files. Only run this on empty shares or when you do not need to keep any data inside them.

### What It Does

* **Reads `unraid_folderlist.txt` dynamically:** Parses unique top-level share names directly from the CSV list (ignores blank lines, comments, and trailing `\r` characters).
* **Unlocks protected directories:** Resets any `0555`-locked parent directories back to `0775` before deletion so removal succeeds cleanly.
* **Removes share folders across drives/pools:** Scans `/mnt/disk[0-9]*`, `/mnt/tank`, `/mnt/cache`, `/mnt/appdata_nvme`, and `/mnt/scratch_ssd` (including capitalised variants) and removes matching share folders.
* **Deletes share configs:** Removes `/boot/config/shares/<share>.cfg` from the USB boot drive so Unraid resets all share settings and comments.
* **Skips missing items safely:** Ignores any share folder or `.cfg` file that does not exist without failing.

### Usage

Place the cleanup script in the same directory as `unraid_folderlist.txt` and run:

### Run directly from GitHub
```bash
mkdir -p /tmp/unraid_setup && cd /tmp/unraid_setup && \
curl -fsSL -o unraid_folderlist.txt "https://raw.githubusercontent.com/ahuacate/unraid/main/common/unraid_folderlist.txt" && \
curl -fsSL -o create_main_shares.sh "https://raw.githubusercontent.com/ahuacate/unraid/main/remove_main_shares.sh" && \
bash remove_main_shares.sh && \
cd ~ && rm -rf /tmp/unraid_setup
```
