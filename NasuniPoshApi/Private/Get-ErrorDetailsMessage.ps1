function Get-ErrorDetailsMessage {
	<#
	.SYNOPSIS
		Returns ErrorDetails.Message when that property exists.

	.DESCRIPTION
		Callers pass an ErrorRecord, a raw Exception, or a mock
		object. ErrorDetails exists only on ErrorRecord. Reading
		it without a property check throws under Set-StrictMode
		and skips HTML-host handling in Format-ErrorMessage.

	.PARAMETER ErrorObject
		The error record, exception, or mock from a failed call.

	.OUTPUTS
		System.String
		The ErrorDetails.Message value, or nothing when the
		property or message is missing.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		$ErrorObject
	)

	if ($null -eq $ErrorObject) {
		return
	}
	if (-not $ErrorObject.PSObject.Properties['ErrorDetails']) {
		return
	}
	$Details = $ErrorObject.ErrorDetails
	if (-not $Details) {
		return
	}
	if (-not $Details.PSObject.Properties['Message']) {
		return
	}
	return $Details.Message
}
