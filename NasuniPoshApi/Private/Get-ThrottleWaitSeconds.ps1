function Get-ThrottleWaitSeconds {
	<#
	.SYNOPSIS
		Reads the NMC availability wait from a throttle message.

	.DESCRIPTION
		Matches "Expected available in N second" or
		"Expected available in N seconds" and returns that wait
		rounded up to the next whole second. Returns nothing when
		the message does not contain the phrase. Callers add
		ThrottleRetryMarginSec themselves.

	.PARAMETER Message
		Exception text or response body to search.

	.OUTPUTS
		System.Double
		The wait in whole seconds. Nothing when the phrase is
		absent.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$Message
	)

	if ($Message -match
		'Expected available in (\d+\.?\d*)\s*seconds?') {
		return [math]::Ceiling([double]$Matches[1])
	}
}
