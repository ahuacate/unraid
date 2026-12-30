#!/bin/bash
set -euo pipefail

LIST_FILE="unraid_folderlist.txt"
SHARE_CFG_DIR="/boot/config/shares"

if [[ ! -f "$LIST_FILE" ]]; then
  echo "[ERROR] $LIST_FILE not found in current directory."
  exit 1
fi

# Extract unique top-level share names from unraid_folderlist.txt
mapfile -t SHARES < <(
  awk -F',' '
    {
      gsub(/\r/, "", $1)
      if ($1 == "" || $1 ~ /^#/) next
      split($1, parts, "/")
      print parts[1]
    }
  ' "$LIST_FILE" | sort -u
)

echo "Found ${#SHARES[@]} top-level shares in $LIST_FILE."

# 1. Unlock 0555 parents and delete share folders from any mounted disk/pool
for base in /mnt/disk[0-9]* /mnt/tank /mnt/cache /mnt/Cache /mnt/appdata_nvme /mnt/Appdata_nvme /mnt/scratch_ssd /mnt/Scratch_ssd; do
  [[ -d "$base" ]] || continue
  for s in "${SHARES[@]}"; do
    target="$base/$s"
    if [[ -d "$target" ]]; then
      echo "Removing $target ..."
      find "$target" -type d -exec chmod 0775 {} +
      rm -rf "$target"
    fi
  done
done

# 2. Remove the matching .cfg files from the USB flash drive (skip if missing)
for s in "${SHARES[@]}"; do
  cfg="$SHARE_CFG_DIR/${s}.cfg"
  if [[ -f "$cfg" ]]; then
    echo "Removing $cfg ..."
    rm -f "$cfg"
  fi
done

echo "Done."
