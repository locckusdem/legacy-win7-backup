<div align="center">

# Legacy Windows 7 Nightly Backup

**A zero-budget, file-level backup for an old office PC: Robocopy to a local mirror, encrypted sync to any cloud with rclone, and push alerts with a single HTTP POST.**

![Platform](https://img.shields.io/badge/platform-Windows%207%20(32--bit)-0078D6?logo=windows&logoColor=white)
![Shell](https://img.shields.io/badge/shell-cmd.exe%20batch-4D4D4D)
![Encryption](https://img.shields.io/badge/encryption-rclone%20crypt-2ea44f)
![Budget](https://img.shields.io/badge/budget-%240-orange)
![Status](https://img.shields.io/badge/status-work%20in%20progress-yellow)

</div>

---

## Why this exists

This is not an enterprise backup product. It is the solution I came up with for one real, very constrained environment: a small office whose "server" is an old all-in-one PC running **Windows 7 (32-bit)** on a mechanical hard drive, with little RAM, a weak CPU, and **no budget** for new hardware or licenses.

The machine has only `cmd.exe` and the outdated PowerShell 2.0 that ships with Windows 7, and no `curl`. Every common recommendation ("just use a modern backup agent", "write it in PowerShell 7", "zip it and upload it") either did not run on it or brought it to its knees. So the goal became: **protect the office's files every night while touching the machine as little as possible.**

## What it does

Every night, a scheduled task runs one batch script in three phases:

```text
[ Workstation shares (SMB) ] + [ local app folder ]
              │
              │  Phase 0: is the source PC reachable? (ping)  ── no ──▶ abort + alert
              │  Phase 1: Robocopy, multi-threaded, over a direct 1 Gbps cable
              ▼
     [ Local mirror on the server disk ]   ── too many errors? ──▶ abort + alert
              │
              │  Phase 2: rclone sync through a crypt remote
              ▼
     [ Any rclone backend: cloud provider, NAS, SFTP... ]  (encrypted at rest)
              └──▶ history/YYYY-MM-DD/   changed or deleted files, kept by date
              │
              ▼
     [ ntfy push notification to the admin's phone ]
```

- **File-level only.** It copies plain files and folders (documents, spreadsheets, mail archives, the accounting app's data files). There is no database engine and no database-level backup involved.
- **Incremental.** After the first run, only the files that changed during the workday move, so the nightly job stays small.
- **Provider-agnostic and encrypted.** rclone's `crypt` remote encrypts file contents and names *before* they leave the machine, so the destination can be any backend rclone supports: a paid cloud you already have, an S3-compatible bucket, an SFTP server or a NAS at home. The provider never sees plaintext.

## Design goals

| Goal | How |
| :--- | :--- |
| Barely touch a weak, old machine | Run at night; file-level copy instead of compression; Robocopy with 4 threads and minimal retries |
| Never overwrite a good backup with a bad one | Abort *before* uploading if the source is unreachable or the local copy fails |
| Survive the loss of the office | Off-site copy through rclone, with a dated history of changed and deleted files |
| Keep client data confidential | Client-side encryption with `rclone crypt`; the storage provider is not trusted |
| Know what happened without logging in | One push notification per run, with a clear severity |
| $0 | Only free tools: Robocopy (built in), rclone, a portable `curl` and ntfy |

## Repository layout

```text
legacy-win7-backup/
├── src/
│   └── backup.bat        # The nightly job (anonymized)
└── docs/
    ├── alerts.md         # What each notification means and what to do
    └── restore.md        # Restoring one file, or everything after a disaster
```

## Roadmap

This repository is being written up from a system that already runs in production. Still to do:

- [ ] Engineering decisions and lessons learned (why no ZIP, why no `/Z`, the `--min-age` trap)
- [ ] rclone `crypt` setup guide, including how to protect `rclone.conf`
- [ ] Scheduled Task setup on Windows 7
- [ ] Known limitations: open files such as Outlook `.pst`, locale-dependent parsing, Windows 7 end of life

---

<sub>All hostnames, paths, shares and addresses in this repository are generic placeholders. Licensed under the [MIT License](LICENSE).</sub>
