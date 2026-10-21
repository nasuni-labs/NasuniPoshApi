# NasuniPoshApi

A PowerShell module that acts as an abstraction layer over the [Nasuni Management Console (NMC) API](https://docs.api.nasuni.com/). It covers the full API surface area and handles authentication, pagination, rate limiting, asynchronous operation tracking, and error recovery internally, so your scripts work with standard PowerShell semantics and never deal with HTTP, JSON, or message polling directly.

## What you get

- **100+ functions** covering every NMC API resource, from volumes and shares to Global File Lock and antivirus violations
- **Full create, read, update, and delete (CRUD) lifecycle** (`Get-`, `New-`, `Set-`, `Remove-`) for every resource the API supports
- **Bulk import and export**: `Import-NasuniShare` reads a CSV and creates or updates shares. `Export-NasuniVolume` writes your environment to Excel (XLSX) with one command
- **Pipeline integration**: output from `Get-NasuniShare` pipes directly into `Set-NasuniShare` or `Remove-NasuniShare` without manually extracting IDs
- **Built-in rate limiting**: the module stays within the NMC's rate limits (5 GET/sec, 1 write/sec) so you never have to think about throttling
- **Profiled timing**: polling intervals for asynchronous operations are tuned from empirical testing to complete as fast as the NMC allows with the fewest possible API calls
- **Error handling that adapts**: automatic retry on 429 throttling, asynchronous failure detection with diagnostic context, and structured error messages that include the operation, resource identifiers, and root cause
- **Cached authentication**: pass `-UserName` to store and reuse a Data Protection API (DPAPI)-encrypted password across sessions; omit `-UserName` and you are prompted on every call
- **Comprehensive help**: every function has full `Get-Help` documentation with synopsis, description, parameter details, and examples

## Support statement

- This module has been validated with the PowerShell and Nasuni versions documented in this README.
- Nasuni Support is limited to the underlying APIs used by the module.
- Nasuni API and protocol bugs or feature requests should be communicated to Nasuni Customer Success.
- GitHub project bugs and feature requests should be submitted as Issues in this repository.

## Quick start

Download the module from the [GitHub repository](https://github.com/nasuni-labs/NasuniPoshApi): click **Code > Download ZIP**, then extract the ZIP to a folder of your choice. If you have git installed, `git clone https://github.com/nasuni-labs/NasuniPoshApi.git` does the same thing.

Open PowerShell, navigate to the extracted folder, and import the module:

```powershell
cd C:\path\to\NasuniPoshApi
Import-Module .\NasuniPoshApi
```

The module is loaded and ready to use. To keep it available permanently without repeating these steps, see [Persistent installation](#persistent-installation).

Pass `-UserName` on each call so the module can store and retrieve your password. The first time you supply a given username, you are prompted for the password. It is cached with Windows DPAPI encryption. On later calls with the same `-UserName`, the password is retrieved automatically. If you omit `-UserName`, you are prompted for both username and password on every call.

```powershell
# Store your NMC hostname and username - you will use them everywhere
$nmc = "nmc.example.com"
$user = "admin"

# List all volumes
Get-NasuniVolume -NmcHostname $nmc -UserName $user

# List all Edge Appliances
Get-NasuniFiler -NmcHostname $nmc -UserName $user

# List shares on a specific volume
Get-NasuniShare -NmcHostname $nmc -UserName $user -VolumeGuid "abc12345-..."
```

> **If you are new to PowerShell:** Every command above returns objects, not plain text. You can pipe them into `Format-Table`, `Where-Object`, `Select-Object`, `Export-Csv`, or any other PowerShell command. Try appending `| Format-List` to any `Get-` command to see all available properties, then use `| Format-Table` with the property names you want.
>
> **If you are experienced with PowerShell:** The module follows standard verb-noun naming, supports `ValueFromPipelineByPropertyName` across matching noun groups, implements `ShouldProcess` on all write operations, and every function has full comment-based help. `Get-Command -Module NasuniPoshApi` and `Get-Help <function> -Full` will get you where you need to go.

## Finding what you need

Every function in the module includes detailed help that you can access directly from PowerShell. Instead of reading through the entire documentation, you can discover functions and get help in context:

```powershell
# List all functions in the module
Get-Command -Module NasuniPoshApi

# Full help for a specific function
Get-Help Set-NasuniShare -Full

# Examples only
Get-Help Import-NasuniShare -Examples

# Parameter list only
Get-Help Export-NasuniVolume -Parameter *
```

The help text is written to be useful, not ceremonial. Each synopsis tells you what the function does in one sentence. Each description covers behavior, defaults, and edge cases. Parameters document valid values, defaults, and interactions with other parameters.

## Volume size reporting

Track volume sizes across your environment, especially useful during data migrations when ingestion is heavy and you need to monitor growth:

```powershell
Export-NasuniVolumeReport -NmcHostname $nmc -OutputFolderPath "C:\Reports" -Format XLSX
```

This produces an Excel workbook with protected size, write cache, snapshot versions, and connected Edge Appliances for every volume. Add `-FolderDepth 1` to break down sizes by top-level subfolder, or `-IncludePending` to estimate data that has completed Phase 1 snapshots but is not yet committed. CSV is the default format. XLSX requires the free `ImportExcel` module, so run `Install-ExcelModule` if you don't have it.

### Filtering volumes and folders

When you have many volumes, you can narrow the report to the ones you care about. All filter parameters accept PowerShell wildcards (`*`, `?`) and are case-insensitive. Volume patterns match against both the volume name and GUID.

```powershell
# Report only volumes whose names start with "ProjectData_" or "Archive_"
Export-NasuniVolumeReport -NmcHostname $nmc -OutputFolderPath "C:\Reports" `
    -IncludeVolume "ProjectData_*", "Archive_*"

# Report all volumes except test and dev
Export-NasuniVolumeReport -NmcHostname $nmc -OutputFolderPath "C:\Reports" `
    -ExcludeVolume "Test_*", "Dev_*"
```

Include is evaluated before Exclude, so you can combine them to select a broad set and then carve out exceptions:

```powershell
# All Finance volumes except the staging one
Export-NasuniVolumeReport -NmcHostname $nmc -OutputFolderPath "C:\Reports" `
    -IncludeVolume "Finance*" -ExcludeVolume "Finance_Staging"
```

When `-FolderDepth` is greater than 0, you can also filter which subfolders are scanned. The `.nasuni` folder is always excluded automatically.

```powershell
# Scan top-level subfolders, but skip "System Volume Information" and "temp"
Export-NasuniVolumeReport -NmcHostname $nmc -OutputFolderPath "C:\Reports" `
    -FolderDepth 1 -ExcludeFolder ".nasuni", "System Volume Information", "temp"

# Scan only the "Projects" and "Data" subfolders on each volume
Export-NasuniVolumeReport -NmcHostname $nmc -OutputFolderPath "C:\Reports" `
    -FolderDepth 1 -IncludeFolder "Projects", "Data"
```

The [`example/ScheduledVolumeReport.ps1`](example/ScheduledVolumeReport.ps1) script includes a filtering configuration section with commented-out examples you can enable.

Every resource type also has its own `Export-` function (`Export-NasuniShare`, `Export-NasuniFiler`, `Export-NasuniFolderQuota`, etc.) for quick inventory dumps to CSV or XLSX.

## Pipeline integration

Functions that share a noun are designed to pipe into each other. Output from `Get-NasuniShare` flows directly into `Set-NasuniShare` and `Remove-NasuniShare`, so you can chain them naturally:

```powershell
# Update a share's comment via pipeline
Get-NasuniShare -NmcHostname $nmc -VolumeGuid $vol |
    Where-Object { $_.name -eq "ProjectData" } |
    Set-NasuniShare -NmcHostname $nmc -Comment "Updated by automation" -PassThru

# Remove all shares matching a pattern
Get-NasuniShare -NmcHostname $nmc -VolumeGuid $vol |
    Where-Object { $_.name -like "Temp_*" } |
    Remove-NasuniShare -NmcHostname $nmc
```

When you pipe a share object in, PowerShell matches the object's properties to the function's parameters automatically, so you only specify the parameters you want to change.

The same pattern holds for every noun group in the module: volumes, NFS exports, folder quotas, pins, auto-cache folders, Global File Lock, blocked clients, and more.

## How write operations work

The NMC API is asynchronous. When you create, update, or delete a resource, the NMC accepts the request and returns immediately. The actual operation is carried out in the background, either on the NMC itself or on an Edge Appliance depending on the resource type.

By default, most functions return as soon as the NMC accepts the request. This is fast and sufficient for most automation. When you need confirmation:

| Switch | What it does |
|---|---|
| `-Verify` | Polls the NMC until the operation is confirmed complete or failed |
| `-PassThru` | Polls for completion, then re-fetches and returns the updated object (implies `-Verify`) |
| `-VerifyTimeoutSeconds N` | Sets the maximum wait time (default: 300 seconds for most operations) |

```powershell
# Asynchronous (default), fast, no waiting
New-NasuniShare -NmcHostname $nmc -VolumeGuid $vol -FilerSerialNumber $filer `
    -Name "Reports" -Path "/reports"

# Wait for confirmation
New-NasuniShare -NmcHostname $nmc -VolumeGuid $vol -FilerSerialNumber $filer `
    -Name "Reports" -Path "/reports" -Verify

# Wait for confirmation and return the created share object
$share = New-NasuniShare -NmcHostname $nmc -VolumeGuid $vol -FilerSerialNumber $filer `
    -Name "Reports" -Path "/reports" -PassThru
```

Global File Lock and cloud credential operations verify by default (they have known failure modes). Use `-NoVerify` to opt out.

## Bulk create from CSV

Prepare a CSV with the required columns and feed it to an `Import-` function:

```powershell
Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc
```

You can export, edit in Excel, and import the same file. `Export-NasuniShare` writes seven ACL columns: `authall`, `ro_users`, `rw_users`, `deny_users`, `ro_groups`, `rw_groups`, and `deny_groups`. Multiple identities in one cell are semicolon-separated.

A share or NFS row with non-blank `id`, `volume_guid`, and `filer_serial_number` updates that resource. A row without `id` creates it. Mixed files are valid. Populated `name` and `path` on a share update row are applied when present. Leftover filled group cells are sent if they have a value. Blank permission cells leave that list unchanged. The whole cell `#CLEAR` wipes that list or optional string. Leftover `auth` JSON is not parsed. On a create row a populated `auth` column triggers a warning pointing to the seven flat ACL columns.

A volume row with non-blank `guid` or `volume_guid` is an update. That row must include either `quota` or a complete remote access pair (`remote_access_enabled` and `access_permissions`). Identity-only update rows and half-present remote pairs are per-row errors. Quota and remote-access columns cannot appear on the same row. Name, provider, and protocols on an update row are ignored.

Create rows may include `quota` or remote access columns. Import runs `New-NasuniVolume`, then `Set-NasuniVolume` for that row when those columns are present.

The function validates required columns, converts boolean text ("TRUE"/"FALSE") to native PowerShell booleans, shows progress, and reports per-row success or failure. Sample CSV files are included with the module for every importable resource. If you do not have the sample files, `Import-NasuniShare` and `Import-NasuniVolume` can generate blank templates with all supported column headers:

```powershell
Import-NasuniShare  -GenerateTemplate -Path ".\Import-NasuniShare.csv"
Import-NasuniVolume -GenerateTemplate -Path ".\Import-NasuniVolume.csv"
```

### Controlling speed vs. confirmation

The examples below use `Import-NasuniShare`, but all `Import-Nasuni*` functions (`Import-NasuniVolume`, `Import-NasuniFolderQuota`, `Import-NasuniNfsExport`, etc.) support the same switches.

**Asynchronous (default)**: maximum throughput. The NMC accepts each item and the function moves immediately to the next row. Best for large imports where speed matters and you will verify results afterward.

```powershell
Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc
```

**`-Verify`**: polls the NMC for each item until confirmed complete or failed. Slower, but you know immediately if anything failed.

```powershell
Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc -Verify
```

**`-PassThru`**: polls for completion, then re-fetches and returns each created object. Useful when you need the created IDs for downstream automation. Implies `-Verify` plus one additional GET per row.

```powershell
$shares = Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc -PassThru
```

> **Watch your paths:** The NMC accepts share creation requests without validating that the path exists or that the case matches. A path that does not exist on the volume, or one that differs only in case (e.g., `\ProjectData` when the actual folder is `\projectdata`), will be accepted by the NMC but fail on the Edge Appliance. You have two strategies to catch these problems:
>
> - **`-ValidatePath`** checks each path against the volume's filesystem *before* submitting the share to the NMC. If a path does not exist, you get an immediate error. If the path exists but the case does not match, you are prompted to confirm the correction. Add **`-Force`** to auto-accept all case corrections without prompting.
> - **`-Verify`** catches path failures *after* the NMC submits the request to the Edge Appliance. The error surfaces as a PowerShell error instead of a silent Sync Error in the NMC UI.
>
> Without either switch, path failures appear only as Sync Errors in the NMC, which you must monitor manually.

### Previewing and retrying with -Interactive

Add `-Interactive` to open a grid-view window showing every row in the CSV. You can sort, filter, and select which items to submit. Only the rows you select are sent to the API.

`-Interactive` opens a selection window. It works on a normal Windows desktop PowerShell session (Windows PowerShell 5.1 or PowerShell 7 with a desktop). It does not work on Server Core, Nano Server, or headless sessions. If the window cannot open, Import stops with an error. Re-run without `-Interactive` to import without a picker.

```powershell
Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc -Interactive
```

This is particularly useful for retrying failed items. If an import of 200 shares completes with 3 failures, re-run the same command with `-Interactive`, deselect everything except the failed rows, and submit only those. No need to edit the CSV or build a new one.

### Error handling during import

Import functions use non-terminating errors by default, so a single failed row does not stop the rest of the import. You can control this with PowerShell's standard `-ErrorAction` preference:

**`-ErrorAction Stop`**: aborts the entire import on the first failure. Useful when any single failure means the whole batch is invalid.

```powershell
Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc -ErrorAction Stop
```

**`-ErrorAction Inquire`**: prompts you on each failure with options to continue, abort, or suspend. Good for supervised imports where you want to decide per item whether to keep going.

```powershell
Import-NasuniShare -Path ".\new-shares.csv" -NmcHostname $nmc -ErrorAction Inquire
```

## Error handling

The module handles errors at multiple layers so your scripts don't have to:

**API throttling (429):** When the NMC returns "Too Many Requests," the module waits and retries automatically, up to three times. You see a warning, and your script keeps running.

**Async operation failures:** When an operation fails (e.g., a snapshot is in progress), the module detects the failure and surfaces it as a PowerShell error with the API's own explanation, so you can handle it with standard `-ErrorAction` preferences.

**Structured error messages:** Error messages include the operation, resource identifiers, and root cause in a concise format:

```
Share '142' update failed (vol: abc12345, fil: 0426ef96): Access denied
```

## Persistent installation

The [Quick start](#quick-start) download-and-import approach works for interactive use. For persistent availability, copy the `NasuniPoshApi` folder to a directory in your `$env:PSModulePath`. This allows you to import the module by name from any location without specifying a path.

> **Tip:** The paths below are the defaults. If your Documents folder is redirected or your environment uses custom module directories, run `$env:PSModulePath -split ';'` to see where PowerShell looks for modules on your machine, and copy to the appropriate directory instead.

**PowerShell 5.1:**

```powershell
$ModulePath = "$env:USERPROFILE\Documents\WindowsPowerShell\Modules\NasuniPoshApi"
Copy-Item -Path .\NasuniPoshApi -Destination $ModulePath -Recurse
```

**PowerShell 7+:**

```powershell
$ModulePath = "$env:USERPROFILE\Documents\PowerShell\Modules\NasuniPoshApi"
Copy-Item -Path .\NasuniPoshApi -Destination $ModulePath -Recurse
```

After copying, import by name:

```powershell
Import-Module NasuniPoshApi
```

### Using the module in scripts

In scripts and scheduled tasks, always reference the module by full path or by `$PSScriptRoot`-relative path rather than by bare name. This avoids failures when the script runs under a different user or working directory:

```powershell
# Relative to the script's own location (preferred)
Import-Module "$PSScriptRoot\..\NasuniPoshApi\NasuniPoshApi.psd1" -Force

# Or use an absolute path
Import-Module "C:\Tools\NasuniPoshApi\NasuniPoshApi.psd1" -Force
```

If the module is installed in `PSModulePath` for the user account that runs the script, the bare name works too - but explicit paths are more reliable for unattended execution.

### Verify installation

```powershell
Get-Module NasuniPoshApi -ListAvailable
```

## Credential management

The module uses token-based authentication against the NMC API. Credentials are cached locally using Windows Data Protection API (DPAPI) encryption. The cache is keyed by username, so you must pass `-UserName` on each call for the module to store or retrieve the password. You can omit `-Password` and let the cache supply it. The first time you use a given username, you are prompted for the password. Later calls with the same `-UserName` reuse the cached password. If you omit `-UserName`, you are prompted for username and password on every call. The broker password on an audit destination, and the passphrase on an encryption-key upload, are not stored in this cache. Pass each one on the call that needs it.

If you ever need to clear a saved credential (e.g., after a password change):

```powershell
# Clear NMC credentials for a specific user
Remove-Password -UserName "admin" -ApplicationName "NasuniPoshApi"

# Clear saved SMTP credentials (used by Export-* functions with -SendEmail)
Remove-Password -UserName "alerts@example.com" -ApplicationName "SMTP"
```

The next function call with that `-UserName` will prompt for a fresh password.

## Scheduled reporting

Any NasuniPoshApi function can run unattended as a Windows Scheduled Task. The examples below use `Export-NasuniVolumeReport`, but the same approach works for any function in the module.

> **Before you begin:**
>
> - Make sure you have completed the [Persistent installation](#persistent-installation) steps. Scheduled tasks are the most common cause of "module not found" errors because they run under a different user account and working directory than your interactive session. The module must either be installed in `PSModulePath` for the task's user account, or the wrapper script must reference it by full path. See [Using the module in scripts](#using-the-module-in-scripts) for the recommended pattern.
> - If your report uses XLSX output (the default in the example script), install the [ImportExcel](https://github.com/dfinke/ImportExcel) module ahead of time by running `Install-ExcelModule` interactively. The wrapper script attempts to install it automatically if missing, but doing it in advance avoids delays and potential permission issues during unattended runs.

### Step 1: Cache credentials

The module stores credentials using Windows DPAPI encryption, which ties them to the Windows user account and machine. Before scheduling a task, run any NasuniPoshApi function once interactively as the same Windows account the scheduled task will use:

```powershell
Get-NasuniVolume -NmcHostname nmc.example.com -UserName admin
```

Enter your password when prompted. From that point on, all functions reuse the cached credential without prompting, including runs from Task Scheduler.

> **Important:** The scheduled task must run as the same Windows user that cached the credentials. If you cache credentials while logged in as `DOMAIN\jsmith` but configure the task to run as `DOMAIN\svc-nasuni`, the task will not be able to decrypt the saved password.
>
> **Service accounts:** If the task runs under a service account that cannot log on interactively, use `runas` to open a PowerShell session as that account and run the caching step there. You may need to temporarily grant the account "Allow log on locally" in local security policy, then revoke it after caching.
>
> ```
> runas /user:DOMAIN\svc-nasuni powershell.exe
> ```

### Step 2: Create a wrapper script

Create a `.ps1` file that imports the module, calls the function you want to automate, and logs all output to a transcript file. A ready-to-use example is included in the repository at [`example/ScheduledVolumeReport.ps1`](example/ScheduledVolumeReport.ps1). Copy it and update the configuration variables at the top:

```powershell
$NmcHostname   = "nmc.example.com"
$UserName      = "admin"
$CustomerName  = "Contoso"
$OutputFolder  = "C:\Reports\Nasuni"
$LogFolder     = "C:\Reports\Nasuni\Logs"
$RetentionDays = 30
```

The script wraps the function call in `Start-Transcript` / `Stop-Transcript` so that all console output is captured to a log file. If something goes wrong during an unattended run, the transcript is the first place to look. After each run, report and log files older than `$RetentionDays` are deleted automatically to prevent unbounded disk growth.

### Step 3: Register the scheduled task

From an elevated PowerShell prompt:

```powershell
$Action  = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File ""C:\Scripts\ScheduledVolumeReport.ps1"""

$Trigger = New-ScheduledTaskTrigger -Daily -At "06:00"

Register-ScheduledTask `
    -TaskName "Nasuni Volume Report" `
    -Action $Action `
    -Trigger $Trigger `
    -User "DOMAIN\ServiceAccount" `
    -Password "prompted-or-supplied" `
    -RunLevel Highest
```

Replace the `-User` and `-Password` values with the Windows account that cached the NMC credentials in Step 1. On PowerShell 7, replace `powershell.exe` with `pwsh.exe`. You can also create the task through the Task Scheduler GUI if you prefer - the key settings are the same.

### Troubleshooting scheduled tasks

| Symptom | Likely cause | Fix |
|---|---|---|
| Task hangs waiting for input | Credentials not cached, or cached under a different user | Run Step 1 as the task's `-User` account |
| "Module not found" error | NasuniPoshApi not in `PSModulePath` for the task user | Use the full path to the module in `Import-Module`, or copy the module to a system-wide `PSModulePath` location |
| "Scripts disabled" error | Execution policy blocks `.ps1` files | Add `-ExecutionPolicy Bypass` to the `-Argument` string (already included in the example above) |
| Task runs but no output files | Wrong working directory or output path | Use absolute paths in the wrapper script for `-OutputFolderPath` and transcript logging |
| Password change breaks the task | DPAPI cache still holds the old password | Run `Remove-Password -UserName "admin" -ApplicationName "NasuniPoshApi"`, then repeat Step 1 to cache the new password |

## Excel export

`Export-*` functions support XLSX output via the [ImportExcel](https://github.com/dfinke/ImportExcel) module. To install it:

```powershell
Install-ExcelModule
```

Or manually:

```powershell
Install-Module ImportExcel -Scope CurrentUser
```

Use `-Format XLSX` or `-Format All` on any `Export-*` function to generate Excel files. Every `Export-*` function can also email the results by providing Simple Mail Transfer Protocol (SMTP) parameters (`-SmtpServer`, `-SmtpFromAddress`, `-SmtpToAddress`). SMTP credentials are cached with DPAPI the same way NMC credentials are.

## Caching and performance

The module caches Edge Appliance metadata (serial number to description mappings) with a configurable time to live (TTL) (default: 5 minutes). This keeps functions fast by avoiding redundant API calls. The cache is:

- **Time-aware**: entries expire after the TTL and are refreshed on next access
- **Controllable**: use `-NoCache` on `Get-` functions to force a fresh fetch, or adjust the global TTL:

```powershell
Set-NasuniPoshApiCacheExpiration -Seconds 600   # 10 minutes
Get-NasuniPoshApiCacheExpiration                # check current setting
```

When you need a subset of a large collection, `-First` and `-Last` reduce API calls to the minimum. `-First N` stops pagination as soon as N items are retrieved, and `-Last N` calculates the right offset so only the final page is fetched. Both are available on all paginated `Get-*` and `Export-*` functions.

```powershell
# Most recent notification
Get-NasuniNotification -NmcHostname $nmc -Last 1

# First 5 shares on a volume
Get-NasuniShare -NmcHostname $nmc -VolumeGuid $vol -First 5
```

## Function reference

The module exports 100+ functions organized by resource type: Volumes, Shares, NFS Exports, NFS host options, Global File Lock, Folder Quotas, Pinning, Auto-Cache, Blocked Clients, Blocked sources, Antivirus Violations, Cloud Credentials, Volume-NEA Settings, File Operations, Snapshots, SMB and FTP sessions, Audit destinations, Encryption keys, Edge Appliances, Volume Reports, and Utilities.

A blocked source user name is sent as `DOMAIN\user`. A bare name can return HTTP 405.

Every function has full create, read, update, and delete (CRUD) lifecycle coverage (`Get-`, `New-`, `Set-`, `Remove-`) where the API supports it, plus `Import-` for bulk CSV creation and `Export-` for inventory dumps to CSV or XLSX. The NMC API does not support volume deletion, so there is no `Remove-NasuniVolume` function. Volumes must be removed through the NMC web UI.

## NMC diagnostics

The module provides direct access to NMC notifications and messages for troubleshooting and monitoring:

```powershell
# Recent errors and warnings
Get-NasuniNotification -NmcHostname $nmc -Priority error,warning

# Unacknowledged notifications only
Get-NasuniNotification -NmcHostname $nmc -Unacknowledged

# Failed messages (share/volume/export operations that didn't sync)
Get-NasuniMessage -NmcHostname $nmc -Status failure

# Clear those failed messages. Pending messages are left in place.
Get-NasuniMessage -NmcHostname $nmc -Status failure |
    Remove-NasuniMessage -NmcHostname $nmc -Confirm:$false

# Start a snapshot, or learn that one is already running
$State = Start-NasuniSnapshot -NmcHostname $nmc `
    -VolumeGuid $vol -FilerSerialNumber $serial

# Messages for a specific filer since a known-good time
Get-NasuniMessage -NmcHostname $nmc -FilerSerialNumber $serial `
    -After (Get-Date).AddHours(-1)
```

When a write operation fails or times out, the module automatically fetches recent failed messages for the same filer and includes a diagnostic summary in the error output.

## Prerequisites

- **PowerShell 4.0** or later (compatible with 5.1 and 7.0+ on Windows)
- **Nasuni Edge Appliance (NEA) 8.5** or higher
- **NMC API v1.2** or higher
- Network access to your Nasuni Management Console (NMC)
- An NMC user account with API access (member of a group with "Enable NMC API Access" enabled)
- *(Optional)* The [ImportExcel](https://github.com/dfinke/ImportExcel) module for XLSX export support

## Troubleshooting

### Prompted for credentials on every call

The DPAPI credential cache is keyed by username. Pass `-UserName` so the module can retrieve the stored password without prompting. Omitting `-UserName` prompts for both username and password on every call, even if a password was cached earlier under that account.

```powershell
Get-NasuniVolume -NmcHostname nmc.example.com -UserName admin
```

### "Module not found" errors

PowerShell can only find a module by bare name (e.g., `Import-Module NasuniPoshApi`) if the module folder is inside one of the directories listed in `$env:PSModulePath`. To see those directories:

```powershell
$env:PSModulePath -split ';'
```

Common causes of "module not found" errors:

- **Wrong PowerShell edition path.** PowerShell 5.1 uses `Documents\WindowsPowerShell\Modules`; PowerShell 7+ uses `Documents\PowerShell\Modules`. If you copied the module to one but are running the other, it will not be found.
- **Different user account.** Each user has their own `PSModulePath`. A module installed under your profile is not visible to a service account or another user running a scheduled task.
- **Working directory changed.** A relative path like `Import-Module .\NasuniPoshApi` only works from the directory that contains the module folder.

To avoid these issues, use full paths or `$PSScriptRoot`-relative paths in scripts (see [Using the module in scripts](#using-the-module-in-scripts)), or install the module to a system-wide `PSModulePath` location such as `C:\Program Files\WindowsPowerShell\Modules`.

### Transport Layer Security (TLS) errors

On PowerShell 5.1, the module configures TLS 1.2 automatically at import time. On PowerShell 7+, TLS is managed by the .NET Core runtime and OS settings, and no manual override is needed. If you encounter TLS-related errors, check that no group policies are restricting protocol versions.

### Certificate errors

Self-signed certificates on the NMC are handled automatically. On PowerShell 5.1, the module sets a global certificate validation policy at import time. On PowerShell 7+, certificate bypass is handled per-request via `-SkipCertificateCheck`.

### Token expiration

API tokens expire after a period of inactivity and are refreshed automatically. If you encounter authentication errors after a long idle period, run:

```powershell
Clear-NasuniPoshApiTokenCache
```

### Rate limit errors

If you see 429 errors despite built-in throttling, another client may be consuming API capacity. The module retries automatically, but sustained 429 errors may require reducing concurrent API consumers.

## Support

For issues, questions, or feature requests, please open an issue in this repository.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
