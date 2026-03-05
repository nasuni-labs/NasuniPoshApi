#Requires -Version 4

<#
.SYNOPSIS
    Quick-start examples for the NasuniPoshApi.

.DESCRIPTION
    This script demonstrates common workflows using the NasuniPoshApi.
    Uncomment and modify each section as needed for your environment.

    Before running, update the $NmcHostname variable below to point to
    your Nasuni Management Console.

.NOTES
    On first run, Get-Password will prompt for your NMC credentials and
    cache them using DPAPI encryption. Subsequent runs authenticate
    transparently.
#>

# -- Configuration ------------------------------------------------------
$NmcHostname = "nmc.example.com"
$ExportPath  = "$env:USERPROFILE\Documents\NasuniReports"

# -- Import the module --------------------------------------------------
Import-Module "$PSScriptRoot\..\NasuniPoshApi" -Force

# -- List all volumes ---------------------------------------------------
# Get-NasuniVolume -NmcHostname $NmcHostname

# -- List all Edge Appliances (NEAs) ------------------------------------
# Get-NasuniFiler -NmcHostname $NmcHostname

# -- List all SMB shares ------------------------------------------------
# Get-NasuniShare -NmcHostname $NmcHostname

# -- Export volume info to CSV ------------------------------------------
# Export-NasuniVolume -NmcHostname $NmcHostname -CsvPath $ExportPath

# -- Export shares to Excel ---------------------------------------------
# Install-ExcelModule  # Only needed once
# Export-NasuniShare -NmcHostname $NmcHostname -Format XLSX

# -- Generate a comprehensive volume report -----------------------------
# Export-NasuniVolumeReport -NmcHostname $NmcHostname `
#     -OutputFolderPath $ExportPath -Format All

# -- Pipeline example: get volumes and their filer settings -------------
# Get-NasuniVolume -NmcHostname $NmcHostname |
#     ForEach-Object {
#         Get-NasuniVolumeFilerSetting -NmcHostname $NmcHostname `
#             -VolumeGuid $_.guid
#     }

# -- Test connectivity to an Edge Appliance -----------------------------
# Test-NasuniEdgeAppliance -Hostname "nea.example.com"

# -- Bulk import shares from CSV ----------------------------------------
# Import-NasuniShare -NmcHostname $NmcHostname `
#     -Path "$PSScriptRoot\csv\Import-NasuniShare.csv"

# -- Clear cached credentials (when switching accounts) -----------------
# Remove-Password -UserName "admin" -ApplicationName "NasuniPoshApi"
