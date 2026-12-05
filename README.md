# Lambda Linux Backup and Restore

A menu-based Bash script for creating and managing compressed folder backups on
Linux. It implements the backup-folder topic from the Network Applications
presentation topics and uses Lambda's two-office business scenario.

## Requirements

- Linux with Bash, GNU `tar`, `find`, `sort`, and `mktemp`
- A user account with read access to the folders being backed up and write
  access to the backup and restore locations

## Run

From the project directory:

```bash
bash backup-menu.sh
```

By default, the script creates and uses `~/Backup`. To choose another backup
location, set `BACKUP_DIR` when starting it:

```bash
BACKUP_DIR="$HOME/LambdaBackups" bash backup-menu.sh
```

## Menu

1. **List backup files** - displays `.tar.gz` backups and their sizes.
2. **Back up a folder** - asks for a folder and archive filename, then creates
   a compressed `.tar.gz` archive.
3. **Restore a backup** - selects an archive and destination. The script asks
   before creating a missing destination folder.
4. **Delete a backup file** - selects an archive and asks for confirmation.
5. **Delete a folder** - lists folders directly inside the current directory
   and asks for confirmation before permanently deleting the selected folder.
6. **Exit** - closes the menu.

Backups contain the selected folder at their top level. Restoring creates that
folder inside the destination. If a folder with the same name already exists,
the restore is stopped rather than overwriting existing data. The restore
extracts to a temporary folder first and rejects archive paths that could
escape the destination.

## Lambda scenario

Use the script to demonstrate how Lambda's Linux development team could keep
compressed copies of project or configuration folders in a designated backup
location, restore a copy when needed, and remove old backups. The default
location is private to the current user; teams that need shared access should
configure an approved shared backup location and its group permissions with
their Linux administrator.

Folder deletion is permanent and is limited to folders directly inside the
directory from which the script was started. The backup directory and any
folder containing it are excluded from that menu. Check the selected path
before confirming deletion, and only restore archives from trusted sources.
