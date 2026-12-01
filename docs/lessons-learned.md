# Engineering decisions and lessons learned

Every line in `backup.bat` is there because something simpler failed first. This page records what was tried, what broke and why the script looks the way it does.

## 1. No ZIP, no RAR: copy plain files

**First attempt:** compress everything into one archive every night and upload it.

**What broke:** compressing 8 to 10 GB on an old dual-core CPU and a mechanical disk pinned the processor at 100% for hours and hammered the disk. Worse, one changed spreadsheet produced a completely new archive, so every night meant uploading the full 8 to 10 GB again.

**Decision:** replicate plain files. Robocopy mirrors only what changed, rclone uploads only what changed, and the nightly delta drops from gigabytes to whatever the office actually touched that day. Compression is not needed for confidentiality either, since `rclone crypt` takes care of that (see [rclone-crypt.md](rclone-crypt.md)).

## 2. No `/Z` or `/ZB` in Robocopy

**First attempt:** restartable mode (`/Z`), and backup mode (`/ZB`), because "backup" sounds right.

**What broke:** on Windows 7, a file held open by another program (Outlook keeps its `.pst` mail archive locked while it runs) made the copy hang on that file instead of moving on, and the job never finished.

**Decision:** no restartable mode. Use multi-threaded copy with minimal retries:

```bat
set "ROBO_OPTS=/MIR /FFT /MT:4 /R:1 /W:2 /NP /TBD"
```

| Flag | Why |
| :--- | :--- |
| `/MIR` | Mirror the source, including deletions, so the local mirror is an exact copy |
| `/FFT` | Compare timestamps with 2-second tolerance, which avoids re-copying everything between file systems with different precision |
| `/MT:4` | Four threads: faster than one, but fewer than the default of 8, to stay gentle on an old HDD |
| `/R:1 /W:2` | One retry after two seconds. The default is **one million retries, 30 seconds apart**, which on a locked file means the job effectively never ends |
| `/NP` | No per-file percentage, which keeps the log readable |
| `/TBD` | Wait for share names to be defined, which helps right after the network comes up |

A locked file now costs one retry and a warning in the log, and the user gets a "with warnings" notification instead of a silent, endless job.

## 3. Robocopy exit codes are a bitmask, not "0 = OK"

A classic mistake is `if %ERRORLEVEL% NEQ 0 goto error`. For Robocopy, `1` means *files were copied successfully*, and values up to `7` are combinations of normal outcomes (extra files, mismatches). Only these matter:

| Code | Meaning | What the script does |
| :---: | :--- | :--- |
| `0`–`7` | Success, possibly with copies or extras | Continue |
| `8`–`15` | Some files failed | Count them; fail only if more than `MAX_FAILED_FILES` |
| `16` or more | Fatal error (share missing, access denied) | Mark the job as failed |

## 4. Never upload a bad local copy

`rclone sync` makes the destination look exactly like the source. If the local mirror is incomplete because the source PC was off or a share disappeared, a blind sync would **delete those files from the remote copy too**, destroying the only good backup.

That is why the script checks before each phase and aborts early:

- **Phase 0:** if the source PC does not answer two pings, nothing runs.
- **Phase 1:** if any job is fatal or exceeds the failed-file threshold, Phase 2 is skipped.

The remote copy is only touched after a local copy that is known to be complete.

## 5. The `--min-age` trap: history that deleted itself

**First attempt:** keep 60 days of history and clean up older files automatically:

```bat
rclone delete secure:office-backup/history --min-age 60d --rmdirs
```

**What broke:** `--min-age` checks a file's *modification time*, not the date it was moved into `history/`. When someone deleted an old file in the office (a template or a document from months ago), the nightly sync correctly moved it to `history/<today>/`, and seconds later the cleanup command saw a file "older than 60 days" and **deleted it permanently**. The safety net was removing exactly the files it existed to protect.

**Decision:** automatic purge disabled. History folders are named by date (`history/YYYY-MM-DD`), so old ones are removed by folder name, not by file age, and only by hand for now.

## 6. A dedicated cable for the heavy traffic

**Situation:** the ISP router had Wi-Fi client isolation (AP isolation) turned on, and its admin panel was locked by a third party, so the PCs could not see each other over Wi-Fi. Pushing gigabytes over a shared Wi-Fi link would also have slowed down everyone else.

**Decision:** a direct Ethernet cable between the source PC and the server, on its own small subnet, while Wi-Fi keeps providing Internet. Two rules make that work on Windows:

- **No default gateway on the wired adapter.** With two gateways, Windows can send Internet traffic out of the cable, which leads nowhere, and both machines appear to lose Internet.
- **Static names in the `hosts` file** (`10.0.0.10  FILESRC`), so Windows does not try to resolve the source PC's name over Wi-Fi.

Result: the LAN copy runs at gigabit speed and never competes with the office's Internet use.

## 7. Windows 7 has no `curl`, and an old certificate store

Sending a push notification only needs one HTTPS POST, but Windows 7 has no `curl`, and its PowerShell 2.0 cannot easily speak modern TLS. The script uses a **portable `curl.exe`** with an explicit CA bundle, so it does not depend on the system's outdated root certificates:

```bat
"%EXE_CURL%" -4 --cacert "%CA_BUNDLE%" --max-time 20 ...
```

`--max-time` matters too: a stuck notification should never keep a finished backup running.

## 8. A self-contained `bin\` folder, pinned on purpose

**Situation:** nothing could be installed or upgraded system-wide. Windows 7 has no package manager, its PowerShell is too old to help, and current releases of the tools no longer run on it.

**Decision:** everything the script needs lives inside `C:\backups\bin\` and is called by full path, so the job never depends on `PATH`, on installers or on what Windows Update still supports:

| File | Why this one |
| :--- | :--- |
| `rclone.exe` | A portable, **deliberately old** build: the last series compiled with a Go version that still runs on Windows 7. Newer releases simply fail to start |
| `curl.exe` | A portable build, since Windows 7 ships without `curl` |
| `curl-ca-bundle.crt` | Its own trusted root certificates, so HTTPS works without relying on Windows 7's outdated certificate store |

The folder can be copied to another machine and the job runs the same way. Two habits come with it:

- **Verify what you drop in.** Download only from the official project pages and compare the SHA-256 hash published with the release; Windows 7 can compute it without extra tools:

  ```bat
  certutil -hashfile C:\backups\bin\rclone.exe SHA256
  ```

- **Refresh the CA bundle now and then.** Root certificates expire and get replaced. If notifications suddenly fail with a certificate error while everything else works, a stale `curl-ca-bundle.crt` is the first suspect.

The trade-off is explicit: pinned binaries stop receiving security fixes. That is acceptable for a job that only talks to two known endpoints, and it is one more reason to retire the machine when possible.

## 9. `cmd.exe` gotchas

- **Save the script as ANSI (or plain ASCII) with CRLF line endings.** UTF-8 with a BOM or Unix LF endings cause strange parsing errors. The repository enforces CRLF through `.gitattributes`.
- **Do not use `::` comments inside parenthesized blocks** (`if (...)`, `for (...)`). `cmd.exe` parses `::` as a label, and inside a block that can break the whole block. Use `rem` there.
- **Robocopy's summary is localized.** The script reads the number of failed files from the summary line, which reads `Archivos:` on a Spanish system and `Files :` on an English one, and the column position changes too. Check the summary on your own machine before trusting the failed-file count.
