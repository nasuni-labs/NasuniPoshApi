function Set-NasuniPoshApiDataPath {
	<#
	.SYNOPSIS
		Sets the module data path for NasuniPoshApi.

	.DESCRIPTION
		Overrides the default directory used for credential key files and
		CSV exports. If the specified path does not exist, it is created
		automatically. This setting persists for the current PowerShell
		session only.

		Use -Default to restore the module default path
		(NASUNI_POSH_API_DATA_PATH environment variable if set,
		otherwise LocalAppData\NasuniPoshApi).

	.PARAMETER Path
		The directory path to use for credential key files and exports.
		The directory will be created if it does not already exist.

	.PARAMETER Default
		Restores the data path to the module default. Uses the
		NASUNI_POSH_API_DATA_PATH environment variable if set,
		otherwise falls back to LocalAppData\NasuniPoshApi.

	.EXAMPLE
		Set-NasuniPoshApiDataPath -Path "D:\NasuniData"

		Sets the module data path to D:\NasuniData. Creates the directory
		if it does not exist.

	.EXAMPLE
		Set-NasuniPoshApiDataPath -Path "$env:USERPROFILE\NasuniExports"

		Sets the data path to a folder in the current user's profile.

	.EXAMPLE
		Set-NasuniPoshApiDataPath -Default

		Restores the data path to the module default.

	.LINK
		Get-NasuniPoshApiDataPath
	#>
	[CmdletBinding(DefaultParameterSetName = 'ByPath')]
	param (
		[Parameter(
			ParameterSetName = 'ByPath',
			Position = 1,
			Mandatory = $true
		)]
		[string]$Path,

		[Parameter(
			ParameterSetName = 'ByDefault',
			Mandatory = $true
		)]
		[switch]$Default
	)

	if ($Default) {
		$Path = if ($env:NASUNI_POSH_API_DATA_PATH) {
			$env:NASUNI_POSH_API_DATA_PATH
		} else {
			Join-Path $env:LOCALAPPDATA 'NasuniPoshApi'
		}
	}

	if (-not (Test-Path $Path)) {
		New-Item -Path $Path -ItemType Directory -Force | Out-Null
		Write-Verbose "Created module data path directory: $Path"
	}

	$script:NasuniPoshApiDataPath = $Path
	Write-Verbose "Module data path set to: $script:NasuniPoshApiDataPath"
}
