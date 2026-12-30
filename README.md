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

## Section 3: Unraid User Home Shares Script

Creates personal home shares (`/mnt/user/<username>`) for existing Unraid users using a cross-platform folder layout compatible with **Windows 11**, **macOS**, and **Linux**.

Because Unraid is designed as a NAS OS rather than a multi-user Linux workstation, users created in the WebGUI do not have a built-in `/home/<user>` directory or `homes` share. This script fills that gap after you create your users in **WebGUI → Users**.

### What It Does

* **Detects WebGUI users automatically:** Reads `/etc/passwd` for custom accounts (UID `>= 1000`, group `100` / `users`, excluding `nobody`) and prompts you to select individual users or all of them.
* **Automatic storage placement:** Uses the mounted **Cache** pool (`/mnt/cache`, case-insensitive) by default. If no cache pool is mounted, it falls back to the first mounted standard array disk (`/mnt/disk*`, sorted numerically) or a mounted ZFS pool (e.g., `tank`).
* **Cross-platform subfolder layout:** Creates the standard folders shared across Windows 11, macOS, and Linux (XDG):
  * `Desktop`
  * `Documents`
  * `Downloads`
  * `Music`
  * `Pictures`
  * `Videos`
  * `Public`
  * `Templates`
  * `.Recycle.Bin` *(optional, for the Recycle Bin plugin)*
* **Protects folder structure:** Sets ownership to `nobody:users` (`99:100`) and permissions to `0775` on leaf folders, then locks each user's root directory to `0555` so standard subfolders cannot be accidentally deleted or renamed.
* **Safe to re-run:** Temporarily unlocks existing `0555` user root folders before creating or updating subfolders, then re-locks them at the end.
* **Updates Unraid share configs:** Writes `shareComment`, `shareUseCache`, and `shareCachePool` directly to `/boot/config/shares/<username>.cfg` so the WebGUI **Shares** tab reflects the description and storage placement.

### Trash Can / Recycle Bin Support

Unraid does not include a built-in trash can for deleted files. To capture deletions over SMB, install the **Recycle Bin** plugin from **Community Applications** and enable it in **Settings → Recycle Bin**.

* Because the script locks each user's root folder to `0555`, pre-create `.Recycle.Bin` by including it in the `SUBFOLDERS` array inside `create_user_shares.sh` so the plugin can write to it without permission errors on the first deletion.
* `.Recycle.Bin` only catches deletions made over **SMB** (Windows, macOS, or Linux). Files deleted via terminal `rm` bypass SMB and are removed permanently.

### Usage

1. Create your users in **Unraid WebGUI → Users → Add User**.
2. Run the script:

### Run directly from GitHub
```bash
mkdir -p /tmp/unraid_setup && cd /tmp/unraid_setup && \
curl -fsSL -o create_main_shares.sh "https://raw.githubusercontent.com/ahuacate/unraid/main/create_user_shares.sh" && \
bash create_user_shares.sh && \
cd ~ && rm -rf /tmp/unraid_setup
bash create_user_shares.sh
```
