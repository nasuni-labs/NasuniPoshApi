function Assert-NasuniPoshApiDataPath {
	<#
	.SYNOPSIS
		Ensures the module data path directory exists, creating
		it on first use.

	.DESCRIPTION
		Checks whether $script:NasuniPoshApiDataPath exists
		on disk and creates it if not. Called by Export-* functions
		before writing files, deferring the filesystem side-effect
		from module import to actual first use.
	#>
	[CmdletBinding()]
	param ()

	if (-not (Test-Path $script:NasuniPoshApiDataPath)) {
		New-Item -Path $script:NasuniPoshApiDataPath `
			-ItemType Directory -Force | Out-Null
		Write-Debug (
			"Created module data path: " +
			"$script:NasuniPoshApiDataPath"
		)
	}
}
