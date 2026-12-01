# Restore runbook

The backup keeps three copies of the data: the original files, the local mirror on the server, and the encrypted off-site copy with a dated history.

## Restore one file

1. **Deleted or overwritten today:** copy it back from the local mirror, `C:\backups\mirror\<Folder>\<File>`.
2. **Deleted or overwritten on an earlier day:** look in the remote history, `secure:office-backup/history/<YYYY-MM-DD>/`, which holds every file that was changed or deleted during that night's sync:

```bat
rclone --config C:\backups\config\rclone.conf ls secure:office-backup/history/2026-10-14
rclone --config C:\backups\config\rclone.conf copy "secure:office-backup/history/2026-10-14/Clients/report.xlsx" D:\restore
```

## Disaster recovery (the office is gone)

Everything needed is the **encrypted remote** and the **`rclone.conf` that holds the crypt keys**. Without that file (or its passwords), the remote copy is unreadable by design, so keep an offline copy of it in a password manager or a sealed physical medium.

1. On any Windows, Linux or macOS machine with Internet access, download the portable [rclone](https://rclone.org/downloads/) binary.
2. Restore `rclone.conf` from its offline copy.
3. Download and decrypt everything:

```bash
rclone --config rclone.conf copy secure:office-backup/mirror ./restore -P --transfers 4
```

4. Or open a single file immediately without downloading everything:

```bash
rclone --config rclone.conf mount secure:office-backup/mirror X: --vfs-cache-mode full
```

The mounted drive shows the decrypted files, read on demand.
