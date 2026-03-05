# Changelog

All notable changes to NasuniPoshApi will be documented in this file.

## [2026.02.27] - Initial release

### Volume management

- `Get-NasuniVolume` -- retrieve volumes with automatic pagination, filer description enrichment, field selection (`-SelectFields`), and optional accessible data calculation (`-IncludeAccessibleData`)
- `Set-NasuniVolume` -- update volume quota and remote access settings with asynchronous default, optional `-Verify` / `-PassThru` for confirmation
- `New-NasuniVolume` -- create volumes with protocol/permissions validation, provider location included only when specified (required for S3 and Google; omit for HCP), Azure location defaults to `'US'` when omitted (the value is syntactically required by the API but functionally irrelevant - storage placement comes from the credential's Storage Account), auto-uppercase for Azure and Google location values, client-side known-location validation via `$KnownLocations` hashtable with `Write-Warning` for unrecognized codes (covers AWS regions, Nasuni Azure codes, Google Cloud regions, and on-premises `None`), client-side `-StorageClass` requirement for Google volumes, `policy_label` auto-derived from `-Policy`, automatic encryption key provisioning, and duplicate detection (`-NoTestForExisting` to skip). `-ProviderShortName` identifies the cloud provider (API field `shortname`, renamed for clarity). `-CredName` resolves a cloud credential by display name to its UUID via `Get-NasuniCloudCredential`, scoped by `-ProviderShortName`; supply `-CredName` or `-CredUuid` (or both for validation)
- `Import-NasuniVolume` -- bulk volume creation from CSV with progress tracking, optional `-Interactive` (Out-GridView) row selection, and `-GenerateTemplate` to create a blank CSV with all supported column headers. CSV template includes `provider_short_name` (cloud provider) and `cred_name` (credential display name) columns; `cred_name` is an alternative to `cred_uuid`
- `Export-NasuniVolume` -- export to CSV, XLSX, or both with optional SMTP email delivery

### Share management

- `Get-NasuniShare` -- retrieve shares filtered by volume, filer, or ID with automatic pagination and filer description enrichment
- `Set-NasuniShare` -- update share properties including name, path, comment, read-only, browseable, hide-unreadable, previous versions, case sensitivity, snapshot directories, home directory support, mobile access, browser access, AIO, veto files, Fruit (macOS), SMB encryption, AGL oplocks, full permission sets (auth-all, RO/RW/deny users and groups), and Web Access settings (shared links, link auth, and link expiration)
- `New-NasuniShare` -- create shares with full parity to `Set-NasuniShare` (all settings, permissions, and Web Access fields), automatic path separator normalization, and name length validation
- `Remove-NasuniShare` -- delete shares with optional verification and `-PassThru` (returns `$true` on sync)
- `Set-NasuniSharePermission` -- convenience wrapper for permission-only updates (auth-all, RO/RW users and groups)
- `Import-NasuniShare` -- bulk share creation from CSV with automatic boolean string conversion and `-GenerateTemplate` to create a blank CSV with all supported column headers
- `Export-NasuniShare` -- export to CSV, XLSX, or both with optional email delivery

### NFS export management

- `Get-NasuniNfsExport` -- retrieve NFS exports with automatic pagination and filer description enrichment
- `Set-NasuniNfsExport` -- update NFS export settings
- `New-NasuniNfsExport` -- create NFS exports with pre-creation duplicate detection (checks for existing export with the same name on the same volume/filer and returns it with a warning instead of failing). Supports `-NoTestForExisting` to skip the check for performance.
- `Remove-NasuniNfsExport` -- delete NFS exports
- `Import-NasuniNfsExport` -- bulk NFS export creation from CSV
- `Export-NasuniNfsExport` -- export to CSV, XLSX, or both with optional email delivery

### Folder quota management

- `Get-NasuniFolderQuota` -- retrieve folder quotas with automatic pagination and filer description enrichment
- `Set-NasuniFolderQuota` -- update folder quota limits
- `New-NasuniFolderQuota` -- create folder quotas with duplicate detection
- `Remove-NasuniFolderQuota` -- delete folder quotas
- `Import-NasuniFolderQuota` -- bulk folder quota creation from CSV
- `Export-NasuniFolderQuota` -- export to CSV, XLSX, or both with optional email delivery

### Pin management

- `Get-NasuniPin` -- retrieve pinned folders (default limit 10,000) with automatic pagination and filer description enrichment
- `Set-NasuniPin` -- update pin mode (`metadata` or `metadata_and_data`)
- `Remove-NasuniPin` -- remove pins
- `Import-NasuniPin` -- bulk pin creation from CSV
- `Export-NasuniPin` -- export to CSV, XLSX, or both with optional email delivery

### Auto-Cache management

- `Get-NasuniAutoCache` -- retrieve auto-cache entries (default limit 10,000) with automatic pagination and filer description enrichment
- `Set-NasuniAutoCache` -- update auto-cache settings
- `Remove-NasuniAutoCache` -- remove auto-cache entries
- `Import-NasuniAutoCache` -- bulk auto-cache creation from CSV
- `Export-NasuniAutoCache` -- export to CSV, XLSX, or both with optional email delivery

### Global File Lock (GFL)

- `Get-NasuniGlobalFileLock` -- retrieve GFL status via two-step POST refresh then GET, returning `GlobalLockingEnabled`, `GlobalLockingMode`, and `GlobalLockingInherited`
- `Set-NasuniGlobalFileLock` -- enable/update GFL with mode selection (`optimized`, `advanced`, `asynchronous`); verifies by default (30s timeout) due to snapshot conflict risk, opt out with `-NoVerify`; retries on HTTP 500 (snapshot contention) for up to 300 seconds with 10-second intervals, warns after 30 seconds
- `Remove-NasuniGlobalFileLock` -- disable GFL; verifies by default; retries on HTTP 500 (snapshot contention) for up to 300 seconds with 10-second intervals, warns after 30 seconds; extracts HTTP status from formatted error message as fallback when the original `WebException` response object is unavailable (e.g., after `Invoke-NasuniRestMethod` wraps the exception); passes `ResourceUri` to `Wait-ApiResult` for message-expiry recovery (matching `Set-NasuniGlobalFileLock` behavior)
- `Import-NasuniGlobalFileLock` -- bulk GFL enablement from CSV with `-NoVerify` opt-out
- `Export-NasuniGlobalFileLock` -- export to CSV, XLSX, or both with optional email delivery

### Blocked client management

- `Get-NasuniBlockedClient` -- retrieve blocked clients (requires Nasuni Edge Appliance (NEA) v9.9+ / Nasuni Management Console (NMC) v22.3+) with automatic pagination and filer description enrichment
- `New-NasuniBlockedClient` -- block a client IP address
- `Remove-NasuniBlockedClient` -- unblock a client
- `Import-NasuniBlockedClient` -- bulk client blocking from CSV
- `Export-NasuniBlockedClient` -- export to CSV, XLSX, or both with optional email delivery

### Antivirus violation management

- `Get-NasuniAntivirusViolation` -- retrieve antivirus violations with automatic pagination and filer description enrichment
- `Remove-NasuniAntivirusViolation` -- resolve violations with explicit `-Action` (`delete_file`, `ignore_violation`)
- `Export-NasuniAntivirusViolation` -- export to CSV, XLSX, or both with optional email delivery

### Cloud credential management

- `Get-NasuniCloudCredential` -- retrieve cloud credentials (secret field masked by API) with automatic pagination and filer description enrichment
- `Set-NasuniCloudCredential` -- update cloud credential properties (name, account, hostname, secret, and note) with optional `-SkipValidation`; verifies by default (30s timeout) due to multi-filer coordination, opt out with `-NoVerify`
- `Export-NasuniCloudCredential` -- export to CSV, XLSX, or both with optional email delivery

### Volume-filer settings

- `Get-NasuniVolumeFilerSetting` -- retrieve per-volume-per-filer settings including auditing, snapshot schedule, and sync schedule sub-objects with automatic pagination and filer description enrichment
- `Set-NasuniVolumeFilerSetting` -- update auditing, snapshot schedule, and sync schedule settings
- `Export-NasuniVolumeFilerSetting` -- export to CSV, XLSX, or both with optional email delivery

### Edge Appliance (filer) management

- `Get-NasuniFiler` -- retrieve Edge Appliances with filer description enrichment plus network information scraped from NMC web interface (CSRF + form POST login, cached)
- `Set-NasuniFiler` -- update Edge Appliance properties with surgical cache invalidation (updates filer lookup cache entry in-place when `-PassThru` is used, clears single entry otherwise)
- `Export-NasuniFiler` -- export to CSV, XLSX, or both with optional email delivery

### Filer health

- `Get-NasuniFilerHealth` -- retrieve Edge Appliance health status with automatic pagination and filer description enrichment
- `Export-NasuniFilerHealth` -- export to CSV, XLSX, or both with optional email delivery

### Volume reporting

- `Get-NasuniVolumeReport` -- comprehensive volume reporting with protected bytes, write cache, and snapshot version data; optional subfolder scanning (`-FolderDepth`), pending data estimation (`-IncludePending`), volume/share/folder include/exclude filters, and configurable retry logic (`-MaxRetries`, `-RetryDelay`)
- `Export-NasuniVolumeReport` -- export volume reports to CSV/XLSX with optional email delivery

### Path and data API

- `Get-NasuniPathInfo` -- retrieve folder path information and statistics via two-step POST refresh then GET with intelligent retry logic and exponential backoff
- `Get-NasuniDataApiFolderContents` -- list folder contents via Data API (requires mobile-enabled share); useful for volumes not accessible via SMB
- `Start-NasuniCacheJob` -- start cache fault jobs (`metadata` or `metadata_and_data` mode); async operation monitored via NMC alerts

### Connectivity testing

- `Test-NasuniEdgeAppliance` -- validate NEA connectivity across CIFS (ports 445/139), NEA HTTPS (port 8443), and Data API authentication with configurable timeouts and individual test skips (`-NoCifsTest`, `-NoNeaTest`, `-NoDataApiTest`)

### Authentication and credentials

- `Get-NasuniApiToken` -- API token acquisition with module-scoped caching, UTC-based expiration tracking (8-hour NMC tokens with 5-minute buffer, immune to timezone and DST changes), and support for both NMC and Data API token types
- `Clear-NasuniPoshApiTokenCache` -- clear cached API tokens
- `Get-NasuniApiHeader` -- build HTTP authorization headers (Token auth for NMC, Basic auth for Data API) with automatic retry on 429 throttle errors during token acquisition (up to 3 retries with server-prescribed wait times)
- `Get-Password` -- Data Protection API (DPAPI)-encrypted credential storage with machine- and user-specific `.key` files, `-SavePassword` persistence, and `-TestScriptBlock` validation
- `Remove-Password` -- remove cached credentials

### API communication

- `Invoke-NasuniRestMethod` -- central API function with automatic token acquisition, request throttling (GET 200ms / writes 1000ms), automatic pagination across all pages, PowerShell Core certificate handling, and structured error formatting. Supports `-MaxItems` for early pagination stop and `-TailItems` for offset-based tail retrieval. Failed requests produce structured error messages that include the operation, resource context, and API response detail when available, so callers see a concise, readable message instead of raw HTTP exception text.
- Built-in rate-limit compliance using script-level stopwatches matching NMC API limits (GET 5/sec, writes 1/sec)
- Automatic retry with exponential backoff on 429 (Too Many Requests) responses via `Wait-ApiThrottleRetry` (configurable max retries)
- Transport Layer Security (TLS) 1.2 configuration and self-signed certificate policy applied at module load
- URL-encode path segments in API URIs per the NMC API spec ("Folder or File path (URL-encoded)"). Paths containing spaces, `#`, `?`, `%`, parentheses, or other reserved URL characters are percent-encoded segment-by-segment while preserving forward-slash delimiters. Affects `Get-NasuniPathInfo`, `Remove-NasuniGlobalFileLock`, `Remove-NasuniAutoCache`, `Start-NasuniCacheJob`, `Remove-NasuniPin`, and `Get-NasuniDataApiFolderContents`

### Pagination controls

- `-First N` on all `Get-*` and `Export-*` functions returns only the first N items from the API. Stops pagination early for efficiency (one API call for `-First 1` regardless of total item count). When specified without `-PageSize`, also sets the API page size to N.
- `-Last N` on all `Get-*` and `Export-*` functions returns only the last N items. Calculates the correct offset from the API's `total` to avoid fetching the full dataset (two API calls regardless of total item count).
- `-PageSize N` on all `Get-*` and `Export-*` functions controls items per API page. `-Limit` is supported as an alias. Zero and negative values use the API default.
- `-First` and `-Last` are mutually exclusive. Zero and negative values are rejected by `[ValidateRange(1, [int]::MaxValue)]`.
- When `-First` or `-Last` exceeds the available item count, all items are returned without error.

### Non-blocking write handling

- All NMC API writes (POST, PATCH, DELETE) are non-blocking; the module provides a two-tier verification model:
  - **Verify by default** (30s timeout): GFL and cloud credential operations -- known failure modes require polling; opt out with `-NoVerify`
  - **Asynchronous by default** (300s timeout when used): all other write operations -- opt in with `-Verify` or `-PassThru`
- `Wait-ApiResult` -- private polling function with per-operation initial delay, exponential backoff filling the time budget (max 10 API calls), optional `MaxBaseIntervalMs` cap for tighter early polling, message expiration handling (404 with resource verification fallback), and structured error reporting for `failure` and timeout outcomes
  - Share operations: 3500ms initial delay with 2000ms base interval cap (tuned from empirical profiling)
  - All other operations: 1250ms initial delay (default; pending per-operation profiler data)
- `-PassThru` on `New-*` / `Set-*` functions polls then re-fetches the resource; on `Remove-*` functions returns `$true` after sync
- `-VerifyTimeoutSeconds` on all write functions to override default timeouts

### Lookup caching

- Shared filer lookup cache (`Get-FilerLookup`) with time-aware, per-hostname, script-scoped caching (default 300s TTL) and surgical invalidation (single-entry update, single-entry clear, hostname clear, or full clear)
- NMC network info cache (`Get-NmcNetworkInfo`) with CSRF-authenticated web scrape, per-hostname caching (300s TTL), and fallback DNS resolution for filers missing from the network info response
- `Get-NasuniPoshApiCacheExpiration` / `Set-NasuniPoshApiCacheExpiration` -- inspect and configure shared cache TTL at runtime
- All `Get-*` functions enrich output with `filer_description` from the filer lookup cache (skip with `-Raw`); `Get-NasuniFiler` additionally enriches with `network_info`
- `-NoCache` on all `Get-*` functions forces a fresh lookup (passes `MaxCacheAgeSeconds = 0`)

### Export infrastructure

- All `Export-*` functions support CSV, XLSX, and All (both) output formats
- XLSX export via `ImportExcel` module with `Install-ExcelModule` helper for installation
- Default export paths use timestamped filenames in the module data path
- Optional SMTP email delivery on all exports via `Send-NasuniMailMessage` with `-MaxAttachmentSizeMB` (default 25 MB) to prevent oversized attachments from being sent
- `-PassThru` returns the exported objects instead of file paths

### Import infrastructure

- All `Import-*` functions accept CSV files for bulk resource creation
- Automatic boolean string conversion (`"TRUE"` / `"FALSE"` to PowerShell booleans)
- Progress bars with item counts for bulk operations
- Optional `-Interactive` mode (Out-GridView) for row selection before import
- Per-item `-Verify` / `-NoVerify` support passed through to underlying creation functions
- `-GenerateTemplate` on `Import-NasuniShare` and `Import-NasuniVolume` to create blank CSV templates with all supported column headers, useful when the sample CSV files are not available

### Diagnostics and tracing

- `Get-NasuniNotification` -- retrieve NMC notifications with automatic pagination and client-side filtering by priority (`-Priority error,warning`), origin (`-Origin`), date (`-After`), and acknowledgment status (`-Unacknowledged`)
- `Get-NasuniMessage` -- retrieve NMC messages with automatic pagination, filer description enrichment, and client-side filtering by status (`-Status failure,pending`), filer (`-FilerSerialNumber`), and date (`-After`)
- `Enable-NasuniPoshApiTrace` / `Disable-NasuniPoshApiTrace` -- toggle raw API request/response payload tracing; uses `Write-Information` on PowerShell 5.0+ with fallback for PowerShell 4.0. Error responses (HTTP status code and body) are traced alongside successful responses when tracing is enabled. When tracing reads the HTTP response stream, the body is cached into `ErrorDetails.Message` so downstream error parsing (`Get-ApiMessage`) can access it without double-reading the stream.
- `Format-ErrorMessage` -- standardized error formatting as `"{Action} failed ({context}): {RootError} (API: {detail})"` with defensive nested exception unwrapping and API error extraction
- `Write-HostMessage` -- standardized console output with tag-based filtering and color coding
- `Get-NasuniPoshApiSyncTiming` -- return accumulated sync timing samples (function name, elapsed seconds, poll count, UTC timestamp) recorded by `-Verify` and `-PassThru` operations; useful for profiling sync performance in bulk operations
- `Clear-NasuniPoshApiSyncTiming` -- clear all accumulated sync timing samples to isolate measurements at the start of a profiling session

### Timeout and error handling

- `VerifyTimeoutSeconds` defaults to 600 seconds (10 minutes) across all non-GFL functions, providing a reliable window for `-Verify` and `-PassThru` operations in environments with higher sync latency. GFL functions use a 30-second default.
- Failed API requests produce script-terminating errors with structured messages; raw HTTP exception text is not exposed to the caller's error stream.

### Module configuration

- `Get-NasuniPoshApiDataPath` / `Set-NasuniPoshApiDataPath` -- inspect and configure the module data directory (default: `$env:LOCALAPPDATA\NasuniPoshApi`, override via `$env:NASUNI_POSH_API_DATA_PATH`)
- Lazy directory creation deferred to first use via `Assert-NasuniPoshApiDataPath`

### Pipeline design

- `[CmdletBinding()]` on all functions
- `ValueFromPipelineByPropertyName` with snake_case aliases (`volume_guid`, `filer_serial_number`) on key parameters for seamless piping between `Get-*`, `Set-*`, and `Remove-*` functions of the same noun
- `process { }` blocks on all pipeline-capable functions for multi-object flow
- `PSCustomObject` output for structured pipeline data

### Compatibility

- PowerShell 4.0 minimum (`#Requires -Version 4`)
- PowerShell 5.1 target (Windows Server 2022)
- PowerShell 7.0+ compatible (version-aware certificate handling, `PSEdition` checks)
- Public/Private function separation with one function per file
- UTF-8 with BOM encoding for ISE compatibility

### Known issues

- `Get-NasuniPathInfo` may fail to return data for subfolders whose names contain spaces, parentheses, hash, ampersand, or other special characters. Under investigation.
