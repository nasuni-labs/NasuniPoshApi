#Requires -Version 4

<#
.SYNOPSIS
    Quick-start examples for the NasuniPoshApi.

.DESCRIPTION
    This script demonstrates common workflows using the NasuniPoshApi.
    Uncomment and modify each section as needed for your environment.

    Before running, update the $NmcHostname and $UserName variables
    below to match your Nasuni Management Console.

.NOTES
    Pass -UserName on each call so the module can store and retrieve
    your password. The first time you supply a given username, you are
    prompted for the password. It is cached with Windows DPAPI
    encryption. Later calls with the same -UserName reuse the cached
    password. Omitting -UserName prompts on every call.
#>

# -- Configuration ------------------------------------------------------
$NmcHostname = "nmc.example.com"
$UserName    = "admin"
$ExportPath  = "$env:USERPROFILE\Documents\NasuniReports"

# -- Import the module --------------------------------------------------
Import-Module "$PSScriptRoot\..\NasuniPoshApi" -Force

# -- List all volumes ---------------------------------------------------
# Get-NasuniVolume -NmcHostname $NmcHostname -UserName $UserName

# -- List all Edge Appliances (NEAs) ------------------------------------
# Get-NasuniFiler -NmcHostname $NmcHostname -UserName $UserName

# -- List all SMB shares ------------------------------------------------
# Get-NasuniShare -NmcHostname $NmcHostname -UserName $UserName

# -- Export volume info to CSV ------------------------------------------
# Export-NasuniVolume -NmcHostname $NmcHostname -UserName $UserName `
#     -CsvPath $ExportPath

# -- Export shares to Excel ---------------------------------------------
# Install-ExcelModule  # Only needed once
# Export-NasuniShare -NmcHostname $NmcHostname -UserName $UserName `
#     -Format XLSX

# -- Generate a comprehensive volume report -----------------------------
# Export-NasuniVolumeReport -NmcHostname $NmcHostname `
#     -UserName $UserName -OutputFolderPath $ExportPath -Format All

# -- Pipeline example: get volumes and their filer settings -------------
# Get-NasuniVolume -NmcHostname $NmcHostname -UserName $UserName |
#     ForEach-Object {
#         Get-NasuniVolumeFilerSetting -NmcHostname $NmcHostname `
#             -UserName $UserName -VolumeGuid $_.guid
#     }

# -- Test connectivity to an Edge Appliance -----------------------------
# Test-NasuniEdgeAppliance -Hostname "nea.example.com"

# -- Bulk import shares from CSV ----------------------------------------
# Import-NasuniShare -NmcHostname $NmcHostname -UserName $UserName `
#     -Path "$PSScriptRoot\csv\Import-NasuniShare.csv"

# -- Cache credentials (optional; avoids prompt on first API call) -------
# Set-Password -UserName $UserName -ApplicationName "NasuniPoshApi"

# -- Clear cached credentials (when switching accounts) -----------------
# Remove-Password -UserName $UserName -ApplicationName "NasuniPoshApi"
