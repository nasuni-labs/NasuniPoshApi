function Disable-NasuniPoshApiTrace {
	<#
	.SYNOPSIS
		Disables raw API payload tracing for all Nasuni module
		functions.

	.DESCRIPTION
		Suppresses API trace output. This reverses the effect
		of Enable-NasuniPoshApiTrace.

	.EXAMPLE
		Disable-NasuniPoshApiTrace

		Turns off API trace output for subsequent commands.

	.OUTPUTS
		None.

	.LINK
		Enable-NasuniPoshApiTrace
	#>
	[CmdletBinding()]
	param ()

	$script:NasuniPoshApiTraceEnabled = $false
	Write-Verbose "API trace disabled."
}
