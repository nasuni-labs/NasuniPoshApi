#-----------------------------------------------------------------------------
# NasuniPoshApi
# PowerShell module for Nasuni Management Console (NMC) API interaction
#
# Author:    Nasuni Corporation
# Copyright: (c) 2026 Nasuni Corporation. All rights reserved.
# License:   MIT -- see LICENSE in the project root
#
# Version and export details are maintained in NasuniPoshApi.psd1.
#-----------------------------------------------------------------------------

# PS 4.0 minimum: [Net.SecurityProtocolType]::Tls12 requires .NET 4.5, which ships with PS 4.0+
#Requires -Version 4

# Dot-source private functions
Get-ChildItem -Path "$PSScriptRoot\Private\*.ps1" | ForEach-Object { . $_.FullName }

# Dot-source public functions
$PublicFunctions = Get-ChildItem -Path "$PSScriptRoot\Public\*.ps1"
$PublicFunctions | ForEach-Object { . $_.FullName }

# Initialize all script-scoped state (caches, defaults, compiled objects)
Initialize-ModuleState

# Configure TLS and certificate policy at module load
Set-CertificatePolicy
Set-TlsType

Export-ModuleMember -Function $PublicFunctions.BaseName
