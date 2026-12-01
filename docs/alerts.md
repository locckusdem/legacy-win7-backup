# Alerts: what each notification means

Every run ends with exactly one push notification sent to an [ntfy](https://ntfy.sh) topic with a single HTTPS POST (portable `curl`, explicit CA bundle, since Windows 7 has no `curl` and an outdated certificate store).

> Topics on the public ntfy.sh server are readable by anyone who knows the name. Use a long random topic, or a self-hosted ntfy server with access control.

| Tag | Title | Priority | Uploaded? | Action |
| :---: | :--- | :---: | :---: | :--- |
| ✅ | **Backup OK** | 3 | Yes | None |
| ⚠️ | **Backup OK (with warnings)** | 3 | Yes | Low: check which files were in use |
| 🚨 | **ERROR Backup: link down** | 5 | No | Check the source PC and the cable |
| 🚨 | **ERROR Backup: local copy failed** | 5 | No | Check shares, permissions and the log |
| 🚨 | **ERROR Backup: remote sync failed** | 4 | No | Check Internet, credentials or quota |

The key safety property: **whenever the local copy is incomplete, nothing is uploaded**, so a bad night never overwrites the last good remote copy.

## ✅ Backup OK

All sources were copied to the local mirror and the changes were synced, encrypted, to the remote. Nothing to do.

## ⚠️ Backup OK (with warnings)

The sync completed, but between 1 and `MAX_FAILED_FILES` files could not be read.

- **Typical causes:** Outlook left open locks its `.pst` archive; a file with broken NTFS permissions.
- **Action (next morning):** open `C:\backups\logs\backup_log.txt`, search for `[WARN]` and Robocopy error lines, and ask users to close the mail client at the end of the day.

## 🚨 ERROR Backup: link down

Phase 0 failed: two pings to the source PC over the direct cable got no answer, and the run aborted before touching the mirror.

- **Typical causes:** the source PC was shut down, a power strip went off, the cable came loose, or the network adapter was disabled.
- **Action:** confirm the source PC is on, check the link LEDs on both RJ45 ports, and `ping` the source host until it answers.

## 🚨 ERROR Backup: local copy failed

Phase 1 failed: a share returned Robocopy code 16 or higher (missing or renamed share, changed SMB credentials), or a job exceeded the failed-file threshold. The upload was cancelled so an incomplete mirror is not replicated.

- **Action:** open the log, find the last `[FATAL]` or `[FAIL]` entry, and check whether a shared folder was renamed or its permissions changed.

## 🚨 ERROR Backup: remote sync failed

Phase 1 succeeded (the local mirror is current), but rclone could not complete the sync.

- **Typical causes:** Internet outage, the Wi-Fi adapter lost its association, an expired OAuth token, or a full storage quota.
- **Action:** check Internet access, then test rclone by hand:

```bat
C:\backups\bin\rclone.exe --config C:\backups\config\rclone.conf lsd secure:
```

If it reports an authentication error, refresh the underlying backend with `rclone config reconnect <backend>:`.

## Test the channel

```bat
C:\backups\bin\curl.exe -4 --cacert C:\backups\bin\curl-ca-bundle.crt --max-time 15 -H "Title: Manual test" -H "Priority: 3" -H "Tags: white_check_mark" -d "ntfy channel works" https://ntfy.sh/change-me-to-a-long-random-topic
```
