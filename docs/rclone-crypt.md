# Setting up the encrypted remote (`rclone crypt`)

The script never uploads to a storage provider directly. It writes to a **crypt remote** named `secure:`, which encrypts file contents, file names and folder names on the server *before* anything leaves it, and then passes the encrypted data to an ordinary backend. The provider only ever stores unreadable blobs.

```text
backup.bat ──▶ secure:  (crypt: encrypts names + contents)
                  │
                  ▼
               cloud:   (any backend: a cloud drive, S3, SFTP, a NAS, a USB disk...)
```

Because encryption happens in rclone and not at the provider, the backend can be swapped without touching the script: change what `cloud:` points to, keep `secure:`.

## 0. Pick an rclone build that runs on Windows 7

Current rclone releases require Windows 10 or newer, because they are compiled with a Go version that dropped Windows 7. On Windows 7 you need an **older release built with Go 1.20 or earlier** (the v1.63.x series). Use the 32-bit (`windows-386`) build on a 32-bit system, and check what you got:

```bat
C:\backups\bin\rclone.exe version
```

The output shows both the rclone version and the Go version it was built with.

> [!WARNING]
> An old rclone binary no longer receives security fixes. That is an accepted risk here, and one more reason to plan the replacement of the Windows 7 machine (see the README's limitations).

## 1. Create the underlying remote (`cloud:`)

Run `rclone config` and create a normal remote named `cloud` for the storage you want to use. Any backend works; a few common choices:

| Destination | rclone backend | Notes |
| :--- | :--- | :--- |
| A cloud drive you already pay for | `drive`, `onedrive`, `dropbox`... | OAuth login; the token is stored in `rclone.conf` |
| Object storage | `s3` (also S3-compatible providers) | Access key and secret in `rclone.conf` |
| A server or NAS you own | `sftp` | SSH key or password |
| A local or USB disk | no remote needed | Use a path such as `E:\offsite` as the crypt target |

Verify it before going further:

```bat
rclone --config C:\backups\config\rclone.conf lsd cloud:
```

## 2. Create the crypt remote (`secure:`)

Run `rclone config` again, create a new remote named `secure`, choose type `crypt`, and answer:

| Setting | Value | Why |
| :--- | :--- | :--- |
| `remote` | `cloud:backups` | A dedicated folder (or bucket) used **only** through `secure:` |
| `filename_encryption` | `standard` | Encrypts file and folder names, so a client's name in a file name is not visible |
| `directory_name_encryption` | `true` | Folder names are encrypted too |
| `password` | Let rclone generate it (256 bits) | |
| `password2` | Let rclone generate it, different from the first | Used as a salt |

The script's paths then live inside the crypt remote:

```bat
set "REMOTE=secure:office-backup/mirror"
set "HISTORY=secure:office-backup/history"
```

The resulting section of `rclone.conf` looks like this (values shortened):

```ini
[secure]
type = crypt
remote = cloud:backups
filename_encryption = standard
directory_name_encryption = true
password = *** obscured ***
password2 = *** obscured ***
```

Under the hood, contents are encrypted with XSalsa20-Poly1305 (NaCl SecretBox), names with AES-256 (EME), and keys are derived from the passwords with scrypt. See the [official crypt documentation](https://rclone.org/crypt/) for the details.

## 3. Test that it is really encrypted

Copy a sample folder through the crypt remote, then list it both ways:

```bat
rclone --config C:\backups\config\rclone.conf copy C:\temp\sample secure:test
rclone --config C:\backups\config\rclone.conf ls secure:test
rclone --config C:\backups\config\rclone.conf ls cloud:backups/
```

The first listing shows readable names; the second shows random-looking names. That second view is all the provider ever sees. To verify integrity later, use `rclone cryptcheck`, not `rclone check`, which cannot compare checksums of encrypted files. Remove the test folder with `rclone purge secure:test` when done.

## 4. Protect `rclone.conf`: it holds every key

`rclone.conf` contains the provider credentials **and** the crypt passwords. Two facts drive how it must be handled:

- **The passwords in it are obscured, not encrypted.** Anyone who copies the file can decode them and read the whole backup.
- **Without it (or the two passwords), the backup is gone.** Data encrypted with a lost password cannot be recovered by anyone, including the provider.

What to do:

1. **Keep an offline copy of the file**, or at least of the two crypt passwords and the crypt settings, somewhere that does not burn down with the office: a password manager, or a sealed printout kept off-site. Test a restore from that copy once (see [restore.md](restore.md)).
2. **Restrict access on the server.** Keep the file in `C:\backups\config\` and remove inherited permissions so only administrators and the account that runs the task can read it:

   ```bat
   icacls C:\backups\config\rclone.conf /inheritance:r /grant:r *S-1-5-32-544:F *S-1-5-18:F "%USERNAME%":R
   ```

   `*S-1-5-32-544` (Administrators) and `*S-1-5-18` (SYSTEM) are well-known SIDs, so the command works on any Windows language, where group names are translated. Replace `%USERNAME%` with the account the Scheduled Task runs as, if it is a different one.
3. **Optionally, encrypt the config file itself** (`rclone config`, option `s) Set configuration password`). For an unattended nightly job, rclone then needs that password at runtime, through the `RCLONE_CONFIG_PASS` environment variable or `--password-command`, which has to live on the same machine. It still keeps the file unreadable to anyone who only copies it.

## What this protects against, and what it does not

| Threat | Protected? |
| :--- | :---: |
| The storage provider, or someone who breaches that account, reading the files | Yes |
| File names revealing client names | Yes (`standard` name encryption) |
| Tampering with the stored files going unnoticed | Yes (authenticated encryption) |
| Someone with admin access to the server itself | No: the local mirror is plaintext on disk |
| Ransomware on the server syncing encrypted garbage to the remote | Partly: changed files are kept in `history/<date>/`, but use a backend with versioning or immutability if you can |
