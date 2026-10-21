#-----------------------------------------------------------------------------
# NasuniPoshApi - Module Manifest
# PowerShell module for Nasuni Management Console (NMC) API interaction
#
# Author:    Nasuni Corporation
# Copyright: (c) 2026 Nasuni Corporation. All rights reserved.
# License:   MIT -- see LICENSE in the project root
#-----------------------------------------------------------------------------

@{

# Script module or binary module file associated with this manifest.
RootModule = 'NasuniPoshApi.psm1'

# Version number of this module.
ModuleVersion = '2026.09.30'

# Supported PSEditions
# CompatiblePSEditions = @()

# ID used to uniquely identify this module
GUID = 'cfd174e2-486e-45e7-89fb-52ec5505cc9e'

# Author of this module
Author = 'Nasuni'

# Company or vendor of this module
CompanyName = 'Nasuni'

# Copyright statement for this module
Copyright = '(c) 2026 Nasuni Corporation. All rights reserved.'

# Description of the functionality provided by this module
Description = 'PowerShell module for Nasuni product APIs'

# Minimum version of the Windows PowerShell engine required by this module
PowerShellVersion = '4.0'

# Name of the Windows PowerShell host required by this module
# PowerShellHostName = ''

# Minimum version of the Windows PowerShell host required by this module
# PowerShellHostVersion = ''

# Minimum version of Microsoft .NET Framework required by this module. This prerequisite is valid for the PowerShell Desktop edition only.
# DotNetFrameworkVersion = ''

# Minimum version of the common language runtime (CLR) required by this module. This prerequisite is valid for the PowerShell Desktop edition only.
# CLRVersion = ''

# Processor architecture (None, X86, Amd64) required by this module
# ProcessorArchitecture = ''

# Modules that must be imported into the global environment prior to importing this module
# RequiredModules = @()

# Assemblies that must be loaded prior to importing this module
# RequiredAssemblies = @()

# Script files (.ps1) that are run in the caller's environment prior to importing this module.
# ScriptsToProcess = @()

# Type files (.ps1xml) to be loaded when importing this module
# TypesToProcess = @()

# Format files (.ps1xml) to be loaded when importing this module
# FormatsToProcess = @()

# Modules to import as nested modules of the module specified in RootModule/ModuleToProcess
# NestedModules = @()

# Functions to export from this module, for best performance, do not use wildcards and do not delete the entry, use an empty array if there are no functions to export.
FunctionsToExport = 'Get-NasuniShare', 'Get-NasuniVolume', 'Get-NasuniFiler',
               'Set-NasuniShare', 'Set-NasuniVolume', 'Set-NasuniFiler',
               'Export-NasuniShare', 'Export-NasuniVolume', 'Export-NasuniFiler',
               'Import-NasuniShare', 'New-NasuniShare', 'Remove-NasuniShare',
               'Set-NasuniSharePermission',
               'Import-NasuniVolume', 'New-NasuniVolume',
               'Get-NasuniPathInfo', 'Get-NasuniDataApiFolderContents',
               'Get-NasuniPin', 'Set-NasuniPin', 'Remove-NasuniPin',
               'Get-NasuniNfsExport', 'Set-NasuniNfsExport',
               'New-NasuniNfsExport', 'Remove-NasuniNfsExport',
               'Import-NasuniNfsExport', 'Export-NasuniNfsExport',
               'Get-NasuniGlobalFileLock', 'Set-NasuniGlobalFileLock',
               'Remove-NasuniGlobalFileLock',
               'Import-NasuniGlobalFileLock', 'Export-NasuniGlobalFileLock',
               'Get-NasuniBlockedClient', 'New-NasuniBlockedClient',
               'Remove-NasuniBlockedClient',
               'Import-NasuniBlockedClient', 'Export-NasuniBlockedClient',
               'Get-NasuniAutoCache', 'Set-NasuniAutoCache',
               'Remove-NasuniAutoCache', 'Import-NasuniAutoCache',
               'Export-NasuniAutoCache',
               'Get-NasuniFolderQuota', 'Set-NasuniFolderQuota',
               'New-NasuniFolderQuota', 'Remove-NasuniFolderQuota',
               'Import-NasuniFolderQuota', 'Export-NasuniFolderQuota',
               'Get-NasuniAntivirusViolation', 'Remove-NasuniAntivirusViolation',
               'Export-NasuniAntivirusViolation',
               'Get-NasuniCloudCredential', 'Set-NasuniCloudCredential',
               'Export-NasuniCloudCredential',
               'Get-NasuniVolumeFilerSetting', 'Set-NasuniVolumeFilerSetting',
               'Export-NasuniVolumeFilerSetting',
               'Get-NasuniFilerHealth', 'Export-NasuniFilerHealth',
               'Get-NasuniNotification', 'Get-NasuniMessage',
               'Remove-NasuniMessage',
               'Get-NasuniSnapshot', 'Start-NasuniSnapshot',
               'Get-NasuniKnownPath', 'New-NasuniDirectory',
               'Get-NasuniAmqpDestination', 'New-NasuniAmqpDestination',
               'Set-NasuniAmqpDestination', 'Remove-NasuniAmqpDestination',
               'Get-NasuniCifsClient', 'Get-NasuniCifsLock',
               'Get-NasuniFtpClient', 'Get-NasuniFtpDirectory',
               'Get-NasuniEncryptionKey', 'New-NasuniEncryptionKey',
               'Get-NasuniBlockedIpAddress', 'New-NasuniBlockedIpAddress',
               'Remove-NasuniBlockedIpAddress',
               'Get-NasuniBlockedUsername', 'New-NasuniBlockedUsername',
               'Remove-NasuniBlockedUsername',
               'Get-NasuniNfsHostOption', 'New-NasuniNfsHostOption',
               'Set-NasuniNfsHostOption', 'Remove-NasuniNfsHostOption',
               'Get-NasuniVolumeConnection', 'Disconnect-NasuniApi',
               'Import-NasuniPin', 'Export-NasuniPin',
               'Start-NasuniCacheJob', 'Get-NasuniApiToken',
               'Clear-NasuniPoshApiTokenCache', 'Get-NasuniApiHeader',
               'Set-NasuniPoshApiDataPath',
               'Get-NasuniPoshApiDataPath', 'Get-Password',
               'Remove-Password', 'Set-Password', 'Invoke-NasuniRestMethod',
               'Format-ErrorMessage', 'Send-NasuniMailMessage',
               'Get-NasuniVolumeReport', 'Export-NasuniVolumeReport',
               'Set-NasuniPoshApiCacheExpiration', 'Get-NasuniPoshApiCacheExpiration',
               'Get-NasuniPoshApiSyncTiming', 'Clear-NasuniPoshApiSyncTiming',
               'Test-NasuniEdgeAppliance',
               'Install-ExcelModule',
               'Enable-NasuniPoshApiTrace', 'Disable-NasuniPoshApiTrace',
               'Write-HostMessage'

# Cmdlets to export from this module, for best performance, do not use wildcards and do not delete the entry, use an empty array if there are no cmdlets to export.
CmdletsToExport = @()

# Variables to export from this module
# VariablesToExport = @()

# Aliases to export from this module, for best performance, do not use wildcards and do not delete the entry, use an empty array if there are no aliases to export.
AliasesToExport = @()

# DSC resources to export from this module
# DscResourcesToExport = @()

# List of all modules packaged with this module
# ModuleList = @()

# List of all files packaged with this module
# FileList = @()

# Private data to pass to the module specified in RootModule/ModuleToProcess. This may also contain a PSData hashtable with additional module metadata used by PowerShell.
PrivateData = @{

    PSData = @{

        Tags = @('Nasuni', 'NMC', 'API', 'PowerShell', 'FileServices',
                 'EdgeAppliance', 'CloudStorage')

        LicenseUri = 'https://github.com/nasuni-labs/NasuniPoshApi/blob/main/LICENSE'

        ProjectUri = 'https://github.com/nasuni-labs/NasuniPoshApi'

        # A URL to an icon representing this module.
        # IconUri = ''

        ReleaseNotes = 'Includes filer lookup caching, surgical cache invalidation, multiple Export-* functions, API trace support, standardized messaging, and enhanced error handling. See CHANGELOG.md for full details.'

    } # End of PSData hashtable

} # End of PrivateData hashtable

# HelpInfo URI of this module
# HelpInfoURI = ''

# Default prefix for commands exported from this module. Override the default prefix using Import-Module -Prefix.
# DefaultCommandPrefix = ''

}

