<div align="center">

# Legacy Windows 7 Nightly Backup

**A zero-budget, file-level 3-2-1 backup for an old office PC that can barely run anything else.**

![Platform](https://img.shields.io/badge/platform-Windows%207%20(32--bit)-0078D6?logo=windows&logoColor=white)
![Shell](https://img.shields.io/badge/shell-cmd.exe%20batch-4D4D4D?logo=windowsterminal&logoColor=white)
![Encryption](https://img.shields.io/badge/encryption-rclone%20crypt-2ea44f?logo=rclone&logoColor=white)
![Budget](https://img.shields.io/badge/budget-%240-orange)
![Status](https://img.shields.io/badge/status-running%20in%20production-brightgreen)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

</div>

---

## Why this exists

This is not an enterprise backup product. It is the solution I built for one real, very constrained environment: a small office whose "server" is an old all-in-one PC running **Windows 7 (32-bit)** on a mechanical hard drive, with little RAM, a weak CPU and **no budget** for new hardware or licenses.

The machine has only `cmd.exe` and the PowerShell 2.0 that ships with Windows 7, and no `curl`. Every common recommendation ("install a modern backup agent", "write it in PowerShell 7", "zip it and upload it") either did not run on it or brought it to its knees. So the goal became: **protect the office's files every night while touching the machine as little as possible.**

> [!NOTE]
> **Scope.** This backs up **plain files and folders**: documents, spreadsheets, mail archives and an accounting application's data files. There is no database server and no database-level backup involved. If you run SQL Server or similar, you need that engine's own backup tools.

## At a glance

| | |
| :--- | :--- |
| **Sources** | Four SMB shares on the main workstation, plus one application folder on the server itself (8 to 10 GB in total) |
| **Local copy** | Robocopy mirror on the server's disk, pulled over a dedicated 1 Gbps cable |
| **Off-site copy** | `rclone sync` through a `crypt` remote: contents and names encrypted before upload, to **any** rclone backend |
| **History** | Every file changed or deleted during a night's sync is kept under `history/YYYY-MM-DD/` |
| **Alerts** | One push notification per run via [ntfy](https://ntfy.sh), with five clear outcomes |
| **Runs on** | Windows 7 32-bit and `cmd.exe`, with a self-contained `bin\` folder: a portable `curl.exe` with its own CA bundle and a deliberately pinned, Windows 7-compatible `rclone.exe`. Nothing installed ([why](docs/lessons-learned.md#8-a-self-contained-bin-folder-pinned-on-purpose)) |

## How it works

```mermaid
flowchart TD
    subgraph Office ["Office (on-site)"]
        direction TB
        PC["<b>Main workstation</b><br/>original files · copy 1"]
        SRV["<b>Windows 7 server</b><br/>local mirror · copy 2"]
        PC -->|"Phase 1 · Robocopy over a direct 1 Gbps cable"| SRV
    end
    SRV -->|"Phase 2 · rclone crypt over the Internet"| Cloud["<b>Any rclone backend</b><br/>encrypted + dated history · copy 3, off-site"]
    SRV -.->|"one HTTPS POST"| Phone["<b>Admin's phone</b><br/>ntfy push alert"]
```

Every night a scheduled task runs [`src/backup.bat`](src/backup.bat):

1. **Phase 0: check the link.** Two pings to the workstation over the direct cable. No answer means the run aborts before touching anything.
2. **Phase 1: copy locally.** Robocopy mirrors each share into `C:\backups\mirror`, with four threads and fail-fast retries so a locked file cannot stall the job. If a share is missing or too many files fail, **the run stops here and nothing is uploaded.**
3. **Phase 2: sync off-site, encrypted.** rclone uploads only what changed, through a `crypt` remote. Files that the sync would overwrite or delete are moved to `history/<today>/` instead of being lost.
4. **Notify.** One push notification tells the admin which of the five outcomes happened.

## See it in action

**1. A normal night.** Only changed files move. A locked mail archive costs one retry and a warning, not a stuck job.

<p align="center"><img src="docs/assets/terminal-nightly-run.svg" alt="Condensed backup log: link check OK, five Robocopy jobs, one warning for a file in use, encrypted sync and finish time" width="860"></p>

**2. The provider never sees the data.** The same three files, read through the crypt remote and as stored at the provider.

<p align="center"><img src="docs/assets/terminal-crypt.svg" alt="rclone ls through the crypt remote shows readable client files; the same listing on the underlying remote shows encrypted names" width="860"></p>

**3. A bad night never overwrites a good backup.** A share disappears, so the upload is cancelled and the off-site copy stays as it was.

<p align="center"><img src="docs/assets/terminal-abort.svg" alt="Backup log where one share returns Robocopy code 16 and the upload is cancelled to protect the remote copy" width="860"></p>

## The 3-2-1 rule, checked

The 3-2-1 rule asks for **3** copies of the data, on **2** different storage devices or media, with **1** of them off-site.

| Rule | How it is met |
| :--- | :--- |
| **3 copies** | The original files on the workstation, the local mirror on the server, and the encrypted off-site copy |
| **2 media** | Two separate disks in two separate machines, plus remote storage at a provider |
| **1 off-site** | The encrypted rclone remote, with a dated history of changed and deleted files |

Two honest caveats:

- **The local mirror is a mirror, not a version history.** `/MIR` copies deletions too, so a file deleted (or encrypted by ransomware) during the day disappears from the mirror that night. Older versions only survive in the off-site `history/` folders.
- **The server's own application folder** (`C:\app_data`) lives on the same disk as its mirror. For that folder, the mirror protects against accidental deletion but not against a disk failure; the off-site copy is the real second copy.

## Design goals

| Goal | How |
| :--- | :--- |
| Barely touch a weak, old machine | Run at night; plain file copy instead of compression; Robocopy with 4 threads and minimal retries |
| Never overwrite a good backup with a bad one | Abort *before* uploading if the source is unreachable or the local copy fails |
| Survive the loss of the office | Off-site copy, with a dated history of changed and deleted files |
| Keep client data confidential | Client-side encryption with `rclone crypt`; the storage provider is not trusted |
| Know what happened without logging in | One push notification per run, with a clear severity |
| $0 | Only free tools: Robocopy (built in), rclone, a portable `curl` and ntfy |

The reasoning behind each choice, including the approaches that failed first, is in [Engineering decisions and lessons learned](docs/lessons-learned.md).

## Quick start

1. **Create the folders** on the machine that will hold the backup:

   ```text
   C:\backups\
   ├── backup.bat      ← copy of src/backup.bat
   ├── bin\            ← rclone.exe, curl.exe, curl-ca-bundle.crt
   ├── config\         ← rclone.conf (restricted permissions)
   ├── logs\
   └── mirror\
   ```

2. **Get the binaries.** A portable `curl.exe` with its CA bundle, and an `rclone.exe` build that still runs on Windows 7 (current releases need Windows 10; see [the crypt guide](docs/rclone-crypt.md#0-pick-an-rclone-build-that-runs-on-windows-7)).
3. **Set up the encrypted remote** `secure:` on top of any backend, following [docs/rclone-crypt.md](docs/rclone-crypt.md).
4. **Edit the configuration block** at the top of `backup.bat`: source host and IP, shares, remote paths and the ntfy URL. Keep it saved as ANSI with CRLF line endings.
5. **Run it once by hand**, then read `logs\backup_log.txt` and confirm the notification arrives (see [docs/alerts.md](docs/alerts.md)).
6. **Schedule it nightly** with Task Scheduler, under an account that can read the shares:

   ```bat
   schtasks /create /tn "Nightly Backup" /tr "C:\backups\backup.bat" /sc daily /st 23:30 /ru <user> /rp *
   ```

## Documentation

| Document | What it covers |
| :--- | :--- |
| [Lessons learned](docs/lessons-learned.md) | Why no ZIP, why no `/Z`, Robocopy exit codes, the `--min-age` trap, the dedicated cable, the pinned `bin\` folder, `cmd.exe` gotchas |
| [rclone crypt setup](docs/rclone-crypt.md) | Choosing a backend, creating the crypt remote, testing it, protecting `rclone.conf` |
| [Alerts](docs/alerts.md) | What each of the five notifications means and what to do |
| [Restore runbook](docs/restore.md) | Restoring one file, a previous version, or everything after a disaster |

## Repository layout

```text
legacy-win7-backup/
├── src/
│   └── backup.bat              # The nightly job (anonymized)
└── docs/
    ├── lessons-learned.md      # Engineering decisions, and what failed first
    ├── rclone-crypt.md         # Encrypted remote setup and key protection
    ├── alerts.md               # Notification guide
    ├── restore.md              # Restore and disaster recovery runbook
    └── assets/                 # Terminal captures used in this README
```

## Known limitations

- **Windows 7 is end of life**, and so is the rclone build it can run: neither gets security fixes. This design keeps an old machine useful; it does not make it safe. The same script should run on Windows 10 or 11 with little or no change, which is the recommended next step.
- **Files in use.** Outlook keeps its `.pst` archive locked while open, so it is skipped with a warning. Application data files copied while the program is running may be inconsistent, which is why the job runs after hours.
- **Locale-dependent parsing.** The history folder date assumes a `DD/MM/YYYY` system date, and the failed-file count reads Robocopy's Spanish summary line. Both need adjusting on other locales (see the comments in the script).
- **No automatic history pruning.** Old `history/` folders are removed by hand, by folder name (see [why](docs/lessons-learned.md#5-the---min-age-trap-history-that-deleted-itself)).

## Roadmap

- [x] Engineering decisions and lessons learned
- [x] rclone `crypt` setup guide, including how to protect `rclone.conf`
- [ ] Step-by-step Scheduled Task guide for Windows 7
- [ ] Safe history pruning by folder date
- [ ] Spanish version of the documentation

---

<sub>All hostnames, paths, shares, client names and addresses in this repository are generic placeholders. Licensed under the [MIT License](LICENSE).</sub>
