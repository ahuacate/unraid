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
curl -fsSL -o unraid_folderlist.txt "[https://raw.githubusercontent.com/](https://raw.githubusercontent.com/)ahuacate/unraid/common/main/unraid_folderlist.txt" && \
curl -fsSL -o create_main_shares.sh "[https://raw.githubusercontent.com/](https://raw.githubusercontent.com/)ahuacate/unraid/main/create_main_shares.sh" && \
bash create_main_shares.sh && \
cd ~ && rm -rf /tmp/unraid_setup
```
