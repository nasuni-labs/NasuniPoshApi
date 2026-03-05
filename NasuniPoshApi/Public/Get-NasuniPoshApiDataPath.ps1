function Get-NasuniPoshApiDataPath {
	<#
	.SYNOPSIS
		Returns the current module data path for NasuniPoshApi.

	.DESCRIPTION
		Returns the directory path used to store credential key files and
		CSV exports. At module import, this defaults to the
		NASUNI_POSH_API_DATA_PATH environment variable (if set), or
		the NasuniPoshApi folder under LocalAppData. It can be changed
		at runtime using Set-NasuniPoshApiDataPath.

	.EXAMPLE
		Get-NasuniPoshApiDataPath

		Returns the current data path, for example:
		C:\Users\jsmith\AppData\Local\NasuniPoshApi

	.EXAMPLE
		$DataPath = Get-NasuniPoshApiDataPath
		Get-ChildItem $DataPath -Filter "*.key"

		Lists all cached credential key files in the module data path.

	.OUTPUTS
		System.String
		The full path to the module data directory.

	.LINK
		Set-NasuniPoshApiDataPath
	#>
	[CmdletBinding()]
	param()

	Write-Output $script:NasuniPoshApiDataPath
}
