#!/bin/bash
set -euo pipefail

SHARE_CFG_DIR="/boot/config/shares"

# Cross-platform standard folders matching Windows 11, macOS, and Linux (XDG)
SUBFOLDERS=(
  "Desktop"
  "Documents"
  "Downloads"
  "Music"
  "Pictures"
  "Videos"
  "Public"
  "Templates"
)

# 0. Sanity check
if ! mountpoint -q "/mnt/user"; then
  echo "[ERROR] /mnt/user is not mounted. Start the Unraid Array first."
  exit 1
fi

# 1. Detect existing Unraid users created in WebGUI (UID >= 1000, group 100 = users)
mapfile -t FOUND_USERS < <(
  awk -F: '$3 >= 1000 && $4 == 100 && $1 != "nobody" { print $1 }' /etc/passwd | sort
)

if [[ ${#FOUND_USERS[@]} -eq 0 ]]; then
  echo "[ERROR] No custom Unraid users found. Create user(s) in WebGUI -> Users first."
  exit 1
fi

echo "Existing Unraid users found:"
for i in "${!FOUND_USERS[@]}"; do
  printf "  %d) %s\n" $((i+1)) "${FOUND_USERS[$i]}"
done
echo "  a) All of the above"
echo ""

SELECTED_USERS=()
while true; do
  read -r -p "Select user number(s) separated by spaces, or 'a' for all: " user_choice < /dev/tty
  if [[ "$user_choice" == "a" || "$user_choice" == "A" ]]; then
    SELECTED_USERS=("${FOUND_USERS[@]}")
    break
  fi

  valid=1
  SELECTED_USERS=()
  for token in $user_choice; do
    if [[ "$token" =~ ^[0-9]+$ ]] && (( token >= 1 && token <= ${#FOUND_USERS[@]} )); then
      SELECTED_USERS+=("${FOUND_USERS[$((token-1))]}")
    else
      echo "Invalid selection: $token"
      valid=0
      break
    fi
  done

  if [[ $valid -eq 1 && ${#SELECTED_USERS[@]} -gt 0 ]]; then
    break
  fi
done
echo ""

# 2. Helper functions to detect cache pool, standard array disk, or ZFS pool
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

# Target priority: Cache pool -> Standard Array (/mnt/disk*) -> ZFS pool
CACHE_POOL="$(find_pool_mount "cache")"
STD_ARRAY_DISK="$(get_array_disk)"
ZFS_TANK="$(find_zfs_tank)"

if [[ -n "$CACHE_POOL" ]]; then
  SELECTED_TARGET="$CACHE_POOL"
  echo "[OK]   Cache pool found -> $SELECTED_TARGET"
elif [[ -n "$STD_ARRAY_DISK" ]]; then
  SELECTED_TARGET="$STD_ARRAY_DISK"
  echo "[WARN] No cache pool mounted; falling back to Array -> $SELECTED_TARGET"
elif [[ -n "$ZFS_TANK" ]]; then
  SELECTED_TARGET="$ZFS_TANK"
  echo "[WARN] No cache pool mounted; falling back to ZFS Pool -> $SELECTED_TARGET"
else
  echo "[ERROR] Neither a mounted cache pool, /mnt/disk* array disk, nor ZFS tank pool was found."
  exit 1
fi
echo ""

set_cfg() {
  local cfg="$1" key="$2" val="$3"
  if [[ -f "$cfg" ]] && grep -q "^${key}=" "$cfg"; then
    sed -i "s|^${key}=.*|${key}=\"${val}\"|" "$cfg"
  else
    echo "${key}=\"${val}\"" >> "$cfg"
  fi
}

mkdir -p "$SHARE_CFG_DIR"

# 3. Create folders, lock parent to 0555, and write .cfg for each selected user
for user in "${SELECTED_USERS[@]}"; do
  user_root="$SELECTED_TARGET/$user"

  if [[ -d "$user_root" ]]; then
    chmod 0775 "$user_root"
  else
    mkdir -p "$user_root"
  fi
  chown nobody:users "$user_root"

  echo "Setting up $user_root ..."
  for sub in "${SUBFOLDERS[@]}"; do
    target="$user_root/$sub"
    mkdir -p "$target"
    chown nobody:users "$target"
    chmod 0775 "$target"
  done

  # Lock parent directory to 0555 so standard subfolders cannot be deleted or renamed
  chmod 0555 "$user_root"

  # Write Unraid share .cfg (comment + storage placement)
  cfg_file="$SHARE_CFG_DIR/${user}.cfg"
  pool_name="$(basename "$SELECTED_TARGET")"

  set_cfg "$cfg_file" "shareComment" "${user^} personal home folder"
  if [[ "$pool_name" =~ ^disk[0-9]+$ ]]; then
    set_cfg "$cfg_file" "shareUseCache" "no"
  else
    set_cfg "$cfg_file" "shareUseCache" "only"
    set_cfg "$cfg_file" "shareCachePool" "$pool_name"
  fi
done

echo ""
echo "Done. Created/updated home shares on $SELECTED_TARGET for: ${SELECTED_USERS[*]}"
