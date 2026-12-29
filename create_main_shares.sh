#!/bin/bash
set -euo pipefail

LIST_FILE="unraid_folderlist.txt"

# Parent folders to KEEP writable at 0775 so apps/Docker can create new sibling subfolders
# (e.g. Docker containers creating /mnt/user/appdata/<container_name>)
UNLOCKED_PARENTS=("appdata")

# 0. Sanity checks
if [[ ! -f "$LIST_FILE" ]]; then
  echo "[ERROR] $LIST_FILE not found in current directory."
  exit 1
fi

if [[ ! -d "/mnt/user" ]]; then
  echo "[ERROR] /mnt/user does not exist. Start the Unraid Array first."
  exit 1
fi

# Helper: resolve the target mount root for a given tier
resolve_tier_path() {
  local tier="$1"
  case "$tier" in
    appdata_nvme)
      if [[ -d "/mnt/appdata_nvme" ]]; then
        echo "/mnt/appdata_nvme"
      elif [[ -d "/mnt/cache" ]]; then
        echo "/mnt/cache"
      else
        echo "/mnt/user"
      fi
      ;;
    scratch_ssd)
      if [[ -d "/mnt/scratch_ssd" ]]; then
        echo "/mnt/scratch_ssd"
      elif [[ -d "/mnt/cache" ]]; then
        echo "/mnt/cache"
      else
        echo "/mnt/user"
      fi
      ;;
    cache)
      if [[ -d "/mnt/cache" ]]; then
        echo "/mnt/cache"
      else
        echo "/mnt/user"
      fi
      ;;
    array|*)
      echo "/mnt/user"
      ;;
  esac
}

# Print tier diagnostics
echo "Checking storage tiers and fallback targets..."
for t in array cache appdata_nvme scratch_ssd; do
  resolved="$(resolve_tier_path "$t")"
  if [[ "$t" == "array" ]]; then
    echo "  [OK]   $t -> $resolved"
  elif [[ "$resolved" == "/mnt/$t" ]]; then
    echo "  [OK]   $t -> $resolved"
  else
    echo "  [WARN] $t -> /mnt/$t not mounted; falling back to $resolved"
  fi
done
echo ""

# Helper: check if a path is in UNLOCKED_PARENTS
is_unlocked_parent() {
  local check="$1"
  for u in "${UNLOCKED_PARENTS[@]}"; do
    [[ "$check" == "$u" ]] && return 0
  done
  return 1
}

# 1. Read folder list and auto-detect every parent directory
declare -A PARENTS=()
ALL_ENTRIES=()

while IFS=',' read -r dir tier desc user group perm; do
  # Strip any trailing carriage return (\r) in case the file was edited on Windows
  dir="${dir%$'\r'}"
  tier="${tier%$'\r'}"
  user="${user%$'\r'}"
  group="${group%$'\r'}"
  perm="${perm%$'\r'}"

  # Skip blank lines and comments
  [[ -z "$dir" || "$dir" == \#* ]] && continue

  base_path="$(resolve_tier_path "$tier")"
  ALL_ENTRIES+=("$dir|$base_path|$user|$group|$perm")

  # Record every ancestor folder as a parent so the last folder inside it is protected
  cur="$dir"
  while [[ "$cur" == */* ]]; do
    cur="${cur%/*}"
    if ! is_unlocked_parent "$cur"; then
      PARENTS["$cur|$base_path"]=1
    fi
  done
done < "$LIST_FILE"

# 2. Temporarily unlock existing parent directories so re-running won't hit Permission denied
for key in "${!PARENTS[@]}"; do
  IFS='|' read -r pdir pbase <<< "$key"
  target="$pbase/$pdir"
  [[ -d "$target" ]] && chmod 0775 "$target"
done

# 3. Create all folders on their resolved tier path with listed owner/group/permissions
echo "Creating folders..."
for entry in "${ALL_ENTRIES[@]}"; do
  IFS='|' read -r dir base_path user group perm <<< "$entry"
  target="$base_path/$dir"
  mkdir -p "$target"
  chown "$user:$group" "$target"
  chmod "$perm" "$target"
done

# 4. Lock every detected parent directory to 0555 (protects all subfolders from delete/rename)
echo "Locking parent directories to 0555..."
for key in "${!PARENTS[@]}"; do
  IFS='|' read -r pdir pbase <<< "$key"
  target="$pbase/$pdir"
  if [[ -d "$target" ]]; then
    chmod 0555 "$target"
  fi
done

echo ""
echo "Done. Created ${#ALL_ENTRIES[@]} entries and locked ${#PARENTS[@]} parent directories to 0555."
