function Enable-NasuniPoshApiTrace {
	<#
	.SYNOPSIS
		Enables raw API payload tracing for all Nasuni module
		functions.

	.DESCRIPTION
		Enables display of API trace output (request headers,
		body, and response JSON) in DarkCyan with sensitive
		values masked.

		Use Disable-NasuniPoshApiTrace to turn tracing off.

	.EXAMPLE
		Enable-NasuniPoshApiTrace
		Get-NasuniVolume -NmcHostname nmc.example.com -Verbose

		Enables API tracing, then retrieves volumes with full
		diagnostic output (Verbose + API trace).

	.OUTPUTS
		None.

	.LINK
		Disable-NasuniPoshApiTrace
	#>
	[CmdletBinding()]
	param ()

	$script:NasuniPoshApiTraceEnabled = $true
	Write-Verbose "API trace enabled. Raw API payloads will be displayed."
}
