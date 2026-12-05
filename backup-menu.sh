#!/usr/bin/env bash

set -o nounset
set -o pipefail

BACKUP_DIR="${BACKUP_DIR:-$HOME/Backup}"
WORKING_DIR="$(pwd -P)"

if ! mkdir -p -- "$BACKUP_DIR"; then
  printf 'Error: could not create backup directory: %s\n' "$BACKUP_DIR" >&2
  exit 1
fi

BACKUP_DIR="$(cd -- "$BACKUP_DIR" && pwd -P)" || {
  printf 'Error: could not access the backup directory.\n' >&2
  exit 1
}
if [[ "$BACKUP_DIR" == / ]]; then
  printf 'Error: the filesystem root cannot be used as the backup directory.\n' >&2
  exit 1
fi

pause() {
  printf '\n'
  read -r -p 'Press Enter to continue...' _ || true
}

list_backups() {
  local -a archives=()
  local archive

  while IFS= read -r -d '' archive; do
    archives+=("$archive")
  done < <(find "$BACKUP_DIR" -maxdepth 1 -type f -name '*.tar.gz' -print0 | sort -z)

  if ((${#archives[@]} == 0)); then
    printf 'No .tar.gz backups found in %s.\n' "$BACKUP_DIR"
    return 1
  fi

  printf 'Backups in %s:\n' "$BACKUP_DIR"
  for archive in "${archives[@]}"; do
    printf '  %s (%s)\n' "$(basename -- "$archive")" "$(du -h -- "$archive" | cut -f1)"
  done
  return 0
}

select_backup() {
  local prompt="$1"
  local archive
  local -a archives=()

  while IFS= read -r -d '' archive; do
    archives+=("$archive")
  done < <(find "$BACKUP_DIR" -maxdepth 1 -type f -name '*.tar.gz' -print0 | sort -z)

  if ((${#archives[@]} == 0)); then
    printf 'No .tar.gz backups found in %s.\n' "$BACKUP_DIR"
    return 1
  fi

  printf '%s\n' "$prompt"
  local i
  for i in "${!archives[@]}"; do
    printf '  %d) %s\n' "$((i + 1))" "$(basename -- "${archives[$i]}")"
  done

  local choice
  local choice_number
  read -r -p 'Choose a backup number (or 0 to cancel): ' choice || return 1
  if [[ ! "$choice" =~ ^[0-9]+$ ]]; then
    printf 'Cancelled: choose a number from the list.\n'
    return 1
  fi
  choice_number=$((10#$choice))
  if ((choice_number == 0)); then
    printf 'Cancelled.\n'
    return 1
  fi
  if ((choice_number > ${#archives[@]})); then
    printf 'Cancelled: choose a number from the list.\n'
    return 1
  fi

  SELECTED_BACKUP="${archives[$((choice_number - 1))]}"
}

backup_folder() {
  local source_input
  local source_dir
  local archive_name
  local archive_path
  local temp_path
  local answer

  read -r -p 'Folder to back up (absolute or relative path): ' source_input || return
  if [[ ! -d "$source_input" ]]; then
    printf 'Error: that folder does not exist.\n'
    return
  fi

  source_dir="$(cd -- "$source_input" && pwd -P)" || {
    printf 'Error: could not access that folder.\n'
    return
  }
  if [[ "$BACKUP_DIR" == "$source_dir" || "$BACKUP_DIR" == "$source_dir/"* ]]; then
    printf 'Error: the selected folder contains the backup directory.\n'
    return
  fi

  read -r -p 'Backup filename (must end in .tar.gz): ' archive_name || return
  if [[ "$archive_name" != "$(basename -- "$archive_name")" || "$archive_name" != *.tar.gz || "$archive_name" == .tar.gz ]]; then
    printf 'Error: enter a filename ending in .tar.gz, without a path.\n'
    return
  fi

  archive_path="$BACKUP_DIR/$archive_name"
  if [[ -d "$archive_path" ]]; then
    printf 'Error: a folder already exists with that backup filename.\n'
    return
  fi
  if [[ -e "$archive_path" ]]; then
    read -r -p 'That backup already exists. Replace it? [y/N]: ' answer || return
    if [[ ! "$answer" =~ ^[Yy]$ ]]; then
      printf 'Backup cancelled.\n'
      return
    fi
  fi

  temp_path="$(mktemp "$BACKUP_DIR/.backup.XXXXXX")" || {
    printf 'Error: could not create a temporary backup file.\n'
    return
  }
  if tar -czf "$temp_path" -C "$(dirname -- "$source_dir")" -- "$(basename -- "$source_dir")"; then
    if mv -f -- "$temp_path" "$archive_path"; then
      printf 'Backup created: %s\n' "$archive_path"
    else
      rm -f -- "$temp_path"
      printf 'Error: could not save the backup as %s.\n' "$archive_path"
    fi
  else
    rm -f -- "$temp_path"
    printf 'Error: backup failed; the previous backup was left unchanged.\n'
  fi
}

restore_backup() {
  local destination
  local answer
  local members
  local member
  local root=''
  local name
  local stage
  local target

  if ! select_backup 'Select a backup to restore:'; then
    return
  fi

  read -r -p 'Folder to restore into: ' destination || return
  if [[ ! -d "$destination" ]]; then
    read -r -p 'That folder does not exist. Create it? [y/N]: ' answer || return
    if [[ ! "$answer" =~ ^[Yy]$ ]]; then
      printf 'Restore cancelled.\n'
      return
    fi
    if ! mkdir -p -- "$destination"; then
      printf 'Error: could not create the destination folder.\n'
      return
    fi
  fi
  destination="$(cd -- "$destination" && pwd -P)" || {
    printf 'Error: could not access the destination folder.\n'
    return
  }

  if ! members="$(tar -tzf "$SELECTED_BACKUP")"; then
    printf 'Error: the selected file is not a readable tar.gz archive.\n'
    return
  fi
  if [[ -z "$members" ]]; then
    printf 'Error: the selected archive is empty.\n'
    return
  fi

  while IFS= read -r member; do
    if [[ "$member" == /* || "$member" == .. || "$member" == ../* || "$member" == */.. || "$member" == */../* ]]; then
      printf 'Error: archive contains an unsafe path; nothing was restored.\n'
      return
    fi
    name="${member%%/*}"
    if [[ -z "$root" ]]; then
      root="$name"
    elif [[ "$name" != "$root" ]]; then
      printf 'Error: archive must contain one top-level folder; nothing was restored.\n'
      return
    fi
  done <<< "$members"

  if [[ -z "$root" || "$root" == . || "$root" == .. || "$root" == */* ]]; then
    printf 'Error: archive does not contain a valid top-level folder.\n'
    return
  fi

  target="$destination/$root"
  if [[ -e "$target" || -L "$target" ]]; then
    printf 'Error: %s already exists. Choose a destination without that folder to avoid overwriting data.\n' "$target"
    return
  fi

  stage="$(mktemp -d "$destination/.restore.XXXXXX")" || {
    printf 'Error: could not create a temporary restore folder.\n'
    return
  }
  if ! tar -xzf "$SELECTED_BACKUP" -C "$stage" --no-same-owner --no-same-permissions; then
    rm -rf -- "$stage"
    printf 'Error: restore failed; temporary files were removed.\n'
    return
  fi
  if [[ ! -d "$stage/$root" ]]; then
    rm -rf -- "$stage"
    printf 'Error: archive does not contain the expected folder; temporary files were removed.\n'
    return
  fi
  if ! mv -- "$stage/$root" "$target"; then
    rm -rf -- "$stage"
    printf 'Error: could not move restored data into the destination.\n'
    return
  fi
  rmdir -- "$stage"
  printf 'Restored %s to %s.\n' "$(basename -- "$SELECTED_BACKUP")" "$target"
}

delete_backup() {
  local answer

  if ! select_backup 'Select a backup to delete:'; then
    return
  fi

  read -r -p "Permanently delete $(basename -- "$SELECTED_BACKUP")? [y/N]: " answer || return
  if [[ ! "$answer" =~ ^[Yy]$ ]]; then
    printf 'Deletion cancelled.\n'
    return
  fi
  if rm -- "$SELECTED_BACKUP"; then
    printf 'Backup deleted.\n'
  else
    printf 'Error: could not delete the backup.\n'
  fi
}

delete_folder() {
  local folder
  local answer
  local -a folders=()

  while IFS= read -r -d '' folder; do
    folder="$(cd -- "$folder" && pwd -P)" || continue
    if [[ "$folder" == "$BACKUP_DIR" || "$BACKUP_DIR" == "$folder/"* ]]; then
      continue
    fi
    folders+=("$folder")
  done < <(find "$WORKING_DIR" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

  if ((${#folders[@]} == 0)); then
    printf 'No eligible folders found directly inside %s.\n' "$WORKING_DIR"
    return
  fi

  printf 'Folders directly inside %s:\n' "$WORKING_DIR"
  local i
  for i in "${!folders[@]}"; do
    printf '  %d) %s\n' "$((i + 1))" "${folders[$i]}"
  done
  local choice
  local choice_number
  read -r -p 'Choose a folder number to delete (or 0 to cancel): ' choice || return
  if [[ ! "$choice" =~ ^[0-9]+$ ]]; then
    printf 'Cancelled: choose a number from the list.\n'
    return
  fi
  choice_number=$((10#$choice))
  if ((choice_number == 0)); then
    printf 'Cancelled.\n'
    return
  fi
  if ((choice_number > ${#folders[@]})); then
    printf 'Cancelled: choose a number from the list.\n'
    return
  fi

  folder="${folders[$((choice_number - 1))]}"
  read -r -p "Permanently delete folder and all its contents at $folder? [y/N]: " answer || return
  if [[ ! "$answer" =~ ^[Yy]$ ]]; then
    printf 'Deletion cancelled.\n'
    return
  fi
  if rm -rf -- "$folder"; then
    printf 'Folder deleted.\n'
  else
    printf 'Error: could not delete the folder.\n'
  fi
}

while true; do
  printf '\n=== Lambda Linux Backup and Restore ===\n'
  printf 'Backup folder: %s\n' "$BACKUP_DIR"
  printf '1) List backup files\n'
  printf '2) Back up a folder\n'
  printf '3) Restore a backup\n'
  printf '4) Delete a backup file\n'
  printf '5) Delete a folder in the current directory\n'
  printf '6) Exit\n'

  read -r -p 'Choose an option: ' option || {
    printf '\nExiting.\n'
    exit 0
  }

  case "$option" in
    1) list_backups || true; pause ;;
    2) backup_folder; pause ;;
    3) restore_backup; pause ;;
    4) delete_backup; pause ;;
    5) delete_folder; pause ;;
    6) printf 'Goodbye.\n'; exit 0 ;;
    *) printf 'Invalid option. Choose 1-6.\n'; pause ;;
  esac
done
