#!/bin/bash
set -euo pipefail

LIST_FILE="unraid_folderlist.txt"
SHARE_CFG_DIR="/boot/config/shares"

# Parent folders to KEEP writable at 0775 so apps/Docker can create new sibling subfolders
UNLOCKED_PARENTS=("appdata")

# 0. Sanity checks
if [[ ! -f "$LIST_FILE" ]]; then
  echo "[ERROR] $LIST_FILE not found in current directory."
  exit 1
fi

if ! mountpoint -q "/mnt/user"; then
  echo "[ERROR] /mnt/user is not mounted. Start the Unraid Array first."
  exit 1
fi

# Helper: find the first mounted standard array disk (numeric sort: disk1, disk2, ..., disk10)
get_array_disk() {
  local d
  while IFS= read -r d; do
    if [[ -n "$d" && -d "$d" ]] && mountpoint -q "$d"; then
      echo "$d"
      return 0
    fi
  done < <(find /mnt -maxdepth 1 -type d -name 'disk[0-9]*' | sort -V)

  echo ""
}

# Helper: find a mounted pool by name (case-insensitive)
find_pool_mount() {
  local wanted="$1"
  local lower_wanted="${wanted,,}"
  local p name
  for p in /mnt/*; do
    [[ -d "$p" ]] || continue
    name="$(basename "$p")"
    if [[ "${name,,}" == "$lower_wanted" ]] && mountpoint -q "$p"; then
      echo "$p"
      return 0
    fi
  done
  echo ""
}

# Helper: find ZFS pool named "tank" (or any non-disk/non-cache/non-nvme/non-scratch ZFS pool)
find_zfs_tank() {
  local tank_mount
  tank_mount="$(find_pool_mount "tank")"
  if [[ -n "$tank_mount" ]]; then
    echo "$tank_mount"
    return 0
  fi

  if command -v zpool >/dev/null 2>&1; then
    local pool lower_pool
    while IFS= read -r pool; do
      [[ -z "$pool" ]] && continue
      lower_pool="${pool,,}"
      if [[ "$lower_pool" =~ ^disk[0-9]+$ || "$lower_pool" == "cache" || "$lower_pool" == "appdata_nvme" || "$lower_pool" == "scratch_ssd" ]]; then
        continue
      fi
      if [[ -d "/mnt/$pool" ]] && mountpoint -q "/mnt/$pool"; then
        echo "/mnt/$pool"
        return 0
      fi
    done < <(zpool list -H -o name 2>/dev/null || true)
  fi

  echo ""
}

STD_ARRAY_DISK="$(get_array_disk)"
ZFS_TANK="$(find_zfs_tank)"

# Select target for "array" tier
ARRAY_TARGET=""
if [[ -n "$STD_ARRAY_DISK" && -n "$ZFS_TANK" ]]; then
  echo "Both a standard array disk and a ZFS pool were detected:"
  echo "  1) Standard Array ($STD_ARRAY_DISK)"
  echo "  2) ZFS Pool       ($ZFS_TANK)"
  echo ""
  while true; do
    read -r -p "Where should 'array' tier folders be created? [1-2]: " choice < /dev/tty
    case "$choice" in
      1)
        ARRAY_TARGET="$STD_ARRAY_DISK"
        break
        ;;
      2)
        ARRAY_TARGET="$ZFS_TANK"
        break
        ;;
      *)
        echo "Please enter 1 or 2."
        ;;
    esac
  done
  echo ""
elif [[ -n "$STD_ARRAY_DISK" ]]; then
  ARRAY_TARGET="$STD_ARRAY_DISK"
elif [[ -n "$ZFS_TANK" ]]; then
  ARRAY_TARGET="$ZFS_TANK"
else
  echo "[ERROR] Neither a mounted /mnt/disk* array disk nor a ZFS tank pool was found."
  exit 1
fi

CACHE_POOL="$(find_pool_mount "cache")"
APPDATA_POOL="$(find_pool_mount "appdata_nvme")"
SCRATCH_POOL="$(find_pool_mount "scratch_ssd")"

# Helper: resolve the target mount root for a given tier
resolve_tier_path() {
  local tier="$1"
  case "$tier" in
    appdata_nvme)
      if [[ -n "$APPDATA_POOL" ]]; then
        echo "$APPDATA_POOL"
      elif [[ -n "$CACHE_POOL" ]]; then
        echo "$CACHE_POOL"
      else
        echo "$ARRAY_TARGET"
      fi
      ;;
    scratch_ssd)
      if [[ -n "$SCRATCH_POOL" ]]; then
        echo "$SCRATCH_POOL"
      elif [[ -n "$CACHE_POOL" ]]; then
        echo "$CACHE_POOL"
      else
        echo "$ARRAY_TARGET"
      fi
      ;;
    cache)
      if [[ -n "$CACHE_POOL" ]]; then
        echo "$CACHE_POOL"
      else
        echo "$ARRAY_TARGET"
      fi
      ;;
    array|*)
      echo "$ARRAY_TARGET"
      ;;
  esac
}

# Print tier diagnostics
echo "Checking storage tiers and fallback targets..."
for t in array cache appdata_nvme scratch_ssd; do
  resolved="$(resolve_tier_path "$t")"
  if [[ "$t" == "array" ]]; then
    echo "  [OK]   $t -> $resolved"
  elif [[ "${resolved,,}" == "/mnt/${t,,}" ]]; then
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

while IFS=',' read -r dir tier desc user group perm || [[ -n "${dir:-}" ]]; do
  # Strip any trailing carriage return (\r)
  dir="${dir%$'\r'}"
  tier="${tier%$'\r'}"
  desc="${desc%$'\r'}"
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

# 2. Temporarily unlock existing parent directories (safe on fresh run)
for key in "${!PARENTS[@]}"; do
  IFS='|' read -r pdir pbase <<< "$key"
  target="$pbase/$pdir"
  if [[ -d "$target" ]]; then
    chmod 0775 "$target"
  fi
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

# 5. Write top-level share comments and storage pool assignments to /boot/config/shares/<share>.cfg
mkdir -p "$SHARE_CFG_DIR"

echo "Updating share comments and storage configs..."
while IFS=',' read -r dir tier desc user group perm || [[ -n "${dir:-}" ]]; do
  dir="${dir%$'\r'}"
  tier="${tier%$'\r'}"
  desc="${desc%$'\r'}"

  # Skip blank lines, comments, and subfolders (only top-level shares have .cfg files)
  [[ -z "$dir" || "$dir" == \#* || "$dir" == */* ]] && continue

  cfg_file="$SHARE_CFG_DIR/${dir}.cfg"
  base_path="$(resolve_tier_path "$tier")"
  pool_name="$(basename "$base_path")"

  if [[ "$base_path" == "$ARRAY_TARGET" && "$pool_name" =~ ^disk[0-9]+$ ]]; then
    use_cache="no"
    cache_pool=""
  else
    use_cache="only"
    cache_pool="$pool_name"
  fi

  set_cfg() {
    local key="$1" val="$2"
    if [[ -f "$cfg_file" ]] && grep -q "^${key}=" "$cfg_file"; then
      sed -i "s|^${key}=.*|${key}=\"${val}\"|" "$cfg_file"
    else
      echo "${key}=\"${val}\"" >> "$cfg_file"
    fi
  }

  set_cfg "shareComment" "$desc"
  set_cfg "shareUseCache" "$use_cache"
  if [[ -n "$cache_pool" ]]; then
    set_cfg "shareCachePool" "$cache_pool"
  fi
done < "$LIST_FILE"

echo ""
echo "Done. Created ${#ALL_ENTRIES[@]} entries, locked ${#PARENTS[@]} parent directories to 0555, and updated share comments."
