#Requires -Version 4

<#
.SYNOPSIS
    Wrapper script for running Export-NasuniVolumeReport as a
    Windows Scheduled Task.

.DESCRIPTION
    This script is designed to run unattended via Task Scheduler.
    It imports the NasuniPoshApi module, calls
    Export-NasuniVolumeReport, and logs all output to a transcript
    file for troubleshooting. After each run, report and log files
    older than $RetentionDays are deleted to prevent unbounded
    disk growth.

    Before scheduling this script:

    1. Cache your NMC credentials by running any NasuniPoshApi
       function once interactively as the same Windows user account
       the scheduled task will use (see example below).

    2. If $Format is set to XLSX or All, install the ImportExcel
       module by running Install-ExcelModule once interactively.
       The script attempts to install it automatically if missing,
       but doing it ahead of time avoids delays and potential
       permission issues during unattended runs.

    Credential caching example:

        Get-NasuniVolume -NmcHostname nmc.example.com -UserName admin

    Enter your password when prompted. The module stores it using
    Windows DPAPI encryption, and subsequent runs (including
    scheduled tasks) reuse it without prompting.

    The same pattern works for any NasuniPoshApi function, not only
    Export-NasuniVolumeReport. Replace the function call below with
    whatever you need to automate.

.NOTES
    To register this script as a daily scheduled task, run the
    following from an elevated PowerShell prompt (adjust paths and
    the time to match your environment):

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

    Key points:
    - The -User must match the account that cached the credentials.
    - Use -RunLevel Highest if the module path requires elevated
      access.
    - On PowerShell 7, replace powershell.exe with pwsh.exe.
#>

# ── Configuration ─────────────────────────────────────────────────
# Update these variables before scheduling.

$NmcHostname   = "nmc.example.com"
$UserName      = "admin"
$CustomerName  = "Contoso"
$OutputFolder  = "C:\Reports\Nasuni"
$LogFolder     = "C:\Reports\Nasuni\Logs"
$Format        = "XLSX"
$FolderDepth   = 1
$RetentionDays = 30

# ── Filtering (optional) ─────────────────────────────────────────
# By default, all volumes are included and ".nasuni" is excluded
# from subfolder scans. Uncomment and adjust the variables below
# to narrow the report scope.
#
# All patterns support PowerShell wildcards (* and ?). Volume
# patterns match case-insensitively against both name and GUID.
# Include is evaluated before Exclude, so Exclude removes matches
# from the included set.
#
# Volume filtering:
# $IncludeVolume = "ProjectData_*", "Archive_*"
# $ExcludeVolume = "Test_*", "Dev_*"
#
# Subfolder filtering (only applies when $FolderDepth > 0):
# $ExcludeFolder = ".nasuni", "System Volume Information", "temp"
# $IncludeFolder = "Projects", "Data"
#
# Share filtering (controls which shares are used for subfolder
# scanning when $FolderDepth > 0):
# $ExcludeShare  = "admin$"

# ── Transcript logging ───────────────────────────────────────────
# Transcripts capture all output for post-run troubleshooting.

if (-not (Test-Path $LogFolder)) {
    New-Item -Path $LogFolder -ItemType Directory -Force |
        Out-Null
}

$Timestamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
Start-Transcript -Path "$LogFolder\VolumeReport_$Timestamp.log"

try {
    # ── Import the module ─────────────────────────────────────────
    # Use a path relative to this script so it works regardless of
    # working directory or PSModulePath. If the module is installed
    # in PSModulePath, you can replace this with:
    #   Import-Module NasuniPoshApi -ErrorAction Stop
    Import-Module "$PSScriptRoot\..\NasuniPoshApi\NasuniPoshApi.psd1" `
        -Force -ErrorAction Stop

    # ── Verify Excel dependency ───────────────────────────────────
    # XLSX output requires the ImportExcel module. If it is missing,
    # attempt to install it automatically. Run Install-ExcelModule
    # once interactively before scheduling to avoid this delay, or
    # use -Format CSV if Excel output is not needed.
    if ($Format -eq 'XLSX' -or $Format -eq 'All') {
        if (-not (Get-Module -ListAvailable -Name ImportExcel)) {
            Write-Host "ImportExcel module not found. Installing..."
            Install-ExcelModule
            if (-not (Get-Module -ListAvailable -Name ImportExcel)) {
                throw (
                    "ImportExcel module is required for XLSX " +
                    "output but could not be installed. Run " +
                    "Install-ExcelModule interactively to " +
                    "diagnose, or set `$Format to 'CSV'."
                )
            }
        }
    }

    # ── Run the report ────────────────────────────────────────────
    $ReportParams = @{
        NmcHostname      = $NmcHostname
        UserName         = $UserName
        CustomerName     = $CustomerName
        OutputFolderPath = $OutputFolder
        FolderDepth      = $FolderDepth
        Format           = $Format
    }
    if ($IncludeVolume) { $ReportParams.IncludeVolume = $IncludeVolume }
    if ($ExcludeVolume) { $ReportParams.ExcludeVolume = $ExcludeVolume }
    if ($ExcludeFolder) { $ReportParams.ExcludeFolder = $ExcludeFolder }
    if ($IncludeFolder) { $ReportParams.IncludeFolder = $IncludeFolder }
    if ($ExcludeShare)  { $ReportParams.ExcludeShare  = $ExcludeShare }

    Export-NasuniVolumeReport @ReportParams

    # ── Email delivery (optional) ─────────────────────────────────
    # To email the report, add SMTP parameters to $ReportParams
    # and uncomment the block below. SMTP credentials are cached
    # separately via DPAPI the first time you provide
    # -SmtpUserName interactively.
    #
    # $ReportParams.SmtpFromAddress = "noreply@example.com"
    # $ReportParams.SmtpToAddress   = "storage-team@example.com"
    # $ReportParams.SmtpServer      = "smtp.office365.com"
    # $ReportParams.UseSsl          = $true
    # Export-NasuniVolumeReport @ReportParams

    # ── Cleanup old files ─────────────────────────────────────────
    $Cutoff = (Get-Date).AddDays(-$RetentionDays)

    Get-ChildItem -Path $OutputFolder -File |
        Where-Object { $_.LastWriteTime -lt $Cutoff } |
        Remove-Item -Force

    Get-ChildItem -Path $LogFolder -Filter "*.log" -File |
        Where-Object { $_.LastWriteTime -lt $Cutoff } |
        Remove-Item -Force
}
catch {
    Write-Error "Scheduled report failed: $_"
    exit 1
}
finally {
    Stop-Transcript
}
