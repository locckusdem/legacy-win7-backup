@echo off
setlocal enabledelayedexpansion
:: ============================================================
::  NIGHTLY FILE BACKUP - LEGACY WINDOWS 7 OFFICE PC
::  Robocopy (direct 1 Gbps link) -> local mirror
::  -> rclone crypt (any backend) -> ntfy push alerts
::
::  Save this file as ANSI with CRLF line endings: cmd.exe on
::  Windows 7 misreads UTF-8 / LF files.
:: ============================================================

:: --- PATHS ---
set "BASE_DIR=C:\backups"
set "BIN_DIR=%BASE_DIR%\bin"
set "MIRROR_DIR=%BASE_DIR%\mirror"
set "LOG_FILE=%BASE_DIR%\logs\backup_log.txt"
set "EXE_RCLONE=%BIN_DIR%\rclone.exe"
set "EXE_CURL=%BIN_DIR%\curl.exe"
set "CA_BUNDLE=%BIN_DIR%\curl-ca-bundle.crt"
:: rclone.conf holds the crypt keys: keep it outside synced folders,
:: restrict its NTFS permissions and keep an offline copy (see docs/restore.md)
set "RCLONE_CONF=%BASE_DIR%\config\rclone.conf"

:: --- SOURCE PC (direct Ethernet cable, no gateway on this subnet) ---
set "SOURCE_HOST=FILESRC"
set "SOURCE_IP=10.0.0.10"

:: --- DESTINATION (an rclone *crypt* remote wrapping any backend) ---
set "REMOTE=secure:office-backup/mirror"
set "HISTORY=secure:office-backup/history"

:: --- NTFY ALERTS (use a long random topic, or a self-hosted server with auth) ---
set "NTFY_URL=https://ntfy.sh/change-me-to-a-long-random-topic"

:: Tolerated files that cannot be read (e.g. a .pst while Outlook is open)
set "MAX_FAILED_FILES=15"
set "FAILED_FILES_TOTAL=0"
set "FAILURES=0"

:: --- ROBOCOPY OPTIONS ---
:: /MIR mirror, /FFT 2-second timestamp tolerance, /MT:4 four threads,
:: /R:1 /W:2 fail fast on locked files, /NP no progress, /TBD wait for share names
set "ROBO_OPTS=/MIR /FFT /MT:4 /R:1 /W:2 /NP /TBD"
:: Caches, temp files and Office lock files. Add known-broken files here.
set "XF_OPTS=/XF *.ost *.tmp ~*"
set "XD_APP=/XD *backup* *-BACKUP"

:: Date for the history folder. Assumes a DD/MM/YYYY system date format.
set "DD=%date:~0,2%"
set "MM=%date:~3,2%"
set "YYYY=%date:~6,4%"
set "TODAY=%YYYY%-%MM%-%DD%"

echo. >> "%LOG_FILE%"
echo ========================================== >> "%LOG_FILE%"
echo [START BACKUP] %date% %time% >> "%LOG_FILE%"

:: ============================================================
:: PHASE 0: CHECK THE DIRECT LINK TO THE SOURCE PC
:: ============================================================
ping -n 2 %SOURCE_IP% >nul
if !errorlevel! NEQ 0 (
    echo [ERROR] %SOURCE_IP% unreachable over the direct link. Aborting. >> "%LOG_FILE%"
    call :Notify "ERROR Backup: link down" "Source PC not reachable over the cable. Run cancelled." "5" "rotating_light"
    exit /b 1
)
echo [NET] Link to %SOURCE_IP% OK. >> "%LOG_FILE%"

:: ============================================================
:: PHASE 1: ROBOCOPY TO THE LOCAL MIRROR
:: ============================================================
call :Job "\\%SOURCE_HOST%\accounting_app"  "%MIRROR_DIR%\AccountingApp"
call :Job "\\%SOURCE_HOST%\mail_archive"    "%MIRROR_DIR%\Mail"
call :Job "\\%SOURCE_HOST%\clients"         "%MIRROR_DIR%\Clients"
call :Job "\\%SOURCE_HOST%\admin"           "%MIRROR_DIR%\Admin"
call :Job "C:\app_data"                     "%MIRROR_DIR%\ServerAppData" "%XD_APP%"

if !FAILURES! GTR 0 (
    echo [ERROR] Local copy failed. Upload cancelled to protect the remote copy. >> "%LOG_FILE%"
    call :Notify "ERROR Backup: local copy failed" "Unreachable shares or too many errors. Check the log." "5" "rotating_light"
    exit /b 1
)

:: ============================================================
:: PHASE 2: ENCRYPTED INCREMENTAL SYNC WITH RCLONE
:: ============================================================
echo [RCLONE] Starting encrypted sync... >> "%LOG_FILE%"

"%EXE_RCLONE%" --config "%RCLONE_CONF%" sync "%MIRROR_DIR%" "%REMOTE%" --backup-dir "%HISTORY%/%TODAY%" --transfers 4 --checkers 4 --fast-list >> "%LOG_FILE%" 2>&1

if !errorlevel! NEQ 0 (
    echo [ERROR] rclone sync failed. >> "%LOG_FILE%"
    call :Notify "ERROR Backup: remote sync failed" "Sync to the remote failed. Check connectivity, credentials or quota." "4" "rotating_light"
    exit /b 1
)

:: History rotation is intentionally NOT automated: --min-age looks at each
:: file's modification time, not at when it was moved into history/, so old
:: files deleted today would be purged immediately. Prune dated folders by name.

echo [OK] Backup finished at %time%. >> "%LOG_FILE%"

:: ============================================================
:: SUCCESS NOTIFICATION
:: ============================================================
if !FAILED_FILES_TOTAL! GTR 0 (
    call :Notify "Backup OK (with warnings)" "Synced. !FAILED_FILES_TOTAL! files skipped because they were in use." "3" "warning"
) else (
    call :Notify "Backup OK" "Local copy and encrypted sync completed without errors." "3" "white_check_mark"
)
exit /b 0

:: ============================================================
:: SUBROUTINE: ROBOCOPY JOB
:: ============================================================
:Job
set "TMPLOG=%BASE_DIR%\logs\_job_tmp.txt"
if exist "%TMPLOG%" del /f /q "%TMPLOG%"

robocopy "%~1" "%~2" %ROBO_OPTS% %XF_OPTS% %~3 /LOG:"%TMPLOG%"
set "RC=!errorlevel!"
type "%TMPLOG%" >> "%LOG_FILE%"

:: Robocopy exit codes: >= 16 fatal (source missing), >= 8 some files failed
if !RC! GEQ 16 (
    echo [FATAL] Source %~1 unreachable. Code !RC! >> "%LOG_FILE%"
    set /a FAILURES+=1
    goto :eof
)

if !RC! GEQ 8 (
    set "ERRCOUNT=0"
    rem Parses the "Files" summary line of a SPANISH-locale Robocopy log ("Archivos:").
    rem On an English system use: find "Files :" and take token %%g instead of %%f.
    for /f "usebackq tokens=1,2,3,4,5,6,7 delims= " %%a in (`type "!TMPLOG!" ^| find "Archivos:" ^| find /v "*.*"`) do set "ERRCOUNT=%%f"
    echo [WARN] %~1 finished with code !RC!. Failed files: !ERRCOUNT! >> "%LOG_FILE%"
    set /a FAILED_FILES_TOTAL+=!ERRCOUNT!
    if !ERRCOUNT! GTR %MAX_FAILED_FILES% (
        echo [FAIL] %~1 exceeded the failed-file threshold: !ERRCOUNT! >> "%LOG_FILE%"
        set /a FAILURES+=1
    )
)
goto :eof

:: ============================================================
:: SUBROUTINE: NTFY NOTIFICATION (a single HTTPS POST with portable curl)
:: ============================================================
:Notify
"%EXE_CURL%" -4 --cacert "%CA_BUNDLE%" --max-time 20 -H "Title: %~1" -H "Priority: %~3" -H "Tags: %~4" -d "%~2" "%NTFY_URL%" >> "%LOG_FILE%" 2>&1
goto :eof
