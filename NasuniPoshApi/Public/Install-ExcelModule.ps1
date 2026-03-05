function Install-ExcelModule {
	<#
	.SYNOPSIS
		Installs the ImportExcel module required for Excel export
		support in Nasuni Export-* functions.

	.DESCRIPTION
		Handles the full installation chain for Excel export
		capability:

		1. Installs the NuGet package provider if missing
		   (required on fresh PowerShell 5.1 systems).
		2. Installs the ImportExcel module from the PowerShell
		   Gallery with -Scope CurrentUser (no admin required).

		If ImportExcel is already installed the function reports
		the installed version and exits. Use -Force to reinstall
		or update to the latest version.

	.PARAMETER Force
		Reinstall or update ImportExcel even if it is already
		installed.

	.EXAMPLE
		Install-ExcelModule

		Installs ImportExcel if not already present.

	.EXAMPLE
		Install-ExcelModule -Force

		Forces reinstall / update of ImportExcel to the latest
		version from the PowerShell Gallery.

	.EXAMPLE
		Export-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin -Format XLSX

		After running Install-ExcelModule, use -Format XLSX or
		-Format All on any Export-Nasuni* function to produce
		.xlsx output.

	.OUTPUTS
		None.

	.LINK
		Export-NasuniVolumeReport

	.LINK
		Export-NasuniVolume

	.LINK
		Export-NasuniShare

	.LINK
		Export-NasuniFiler

	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[switch]$Force
	)

	try {
		$ExistingModule = Get-Module -ListAvailable -Name ImportExcel |
			Sort-Object Version -Descending |
			Select-Object -First 1

		if ($ExistingModule -and -not $Force) {
			Write-HostMessage (
				"ImportExcel module is already installed " +
				"(version $($ExistingModule.Version)). " +
				"Use -Force to reinstall or update."
			) -Tags 'InstallExcelModule'
			return
		}

		if ($ExistingModule -and $Force) {
			Write-Verbose (
				"ImportExcel $($ExistingModule.Version) found. " +
				"-Force specified; updating to latest."
			)
		}

		#region NuGet provider
		$NuGet = Get-PackageProvider -ListAvailable -Name NuGet `
			-ErrorAction SilentlyContinue

		if (-not $NuGet) {
			if ($PSCmdlet.ShouldProcess(
				"NuGet package provider",
				"Install for CurrentUser")) {
				Write-Verbose "Installing NuGet package provider..."
				Install-PackageProvider -Name NuGet `
					-Scope CurrentUser `
					-Force `
					-Verbose:$false |
					Out-Null
				Write-Verbose "NuGet package provider installed."
			}
		} else {
			Write-Verbose (
				"NuGet package provider already present " +
				"(version $($NuGet.Version))."
			)
		}
		#endregion NuGet provider

		#region ImportExcel module
		if ($PSCmdlet.ShouldProcess(
			"ImportExcel module",
			"Install for CurrentUser from PowerShell Gallery")) {
			$InstallParams = @{
				Name        = 'ImportExcel'
				Scope       = 'CurrentUser'
				Force       = $true
				Verbose     = $false
				ErrorAction = 'Stop'
			}

			if ($ExistingModule) {
				Write-HostMessage "Updating ImportExcel module..." -Tags 'InstallExcelModule'
			} else {
				Write-HostMessage "Installing ImportExcel module..." -Tags 'InstallExcelModule'
			}

			Install-Module @InstallParams

			$Installed = Get-Module -ListAvailable -Name ImportExcel |
				Sort-Object Version -Descending |
				Select-Object -First 1

			if ($Installed) {
				Write-HostMessage (
					"ImportExcel $($Installed.Version) installed " +
					"successfully. Use -Format XLSX or " +
					"-Format All on Export-Nasuni* functions."
				) -Tags 'InstallExcelModule'
			} else {
				Write-Warning (
					"Install-Module completed but ImportExcel " +
					"could not be verified. Try importing it " +
					"manually: Import-Module ImportExcel"
				)
			}
		}
		#endregion ImportExcel module
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Install Excel support" `
			-Context @{} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
