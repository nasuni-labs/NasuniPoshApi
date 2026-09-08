function Test-ClearSentinel {
	<#
	.SYNOPSIS
		Returns $true when the value is the #CLEAR token.

	.DESCRIPTION
		The whole value must be #CLEAR after trim. Comparison is
		case-insensitive. Blank is not a clear. An array counts
		as a clear only when it has one element that is #CLEAR.
	#>
	[CmdletBinding()]
	param (
		[AllowNull()]
		[AllowEmptyString()]
		[AllowEmptyCollection()]
		$InputObject
	)

	if ($null -eq $InputObject) {
		return $false
	}

	if ($InputObject -is [System.Array]) {
		if ($InputObject.Count -ne 1) {
			return $false
		}
		$Text = [string]$InputObject[0]
	} else {
		$Text = [string]$InputObject
	}

	return $Text.Trim().Equals(
		'#CLEAR',
		[System.StringComparison]::OrdinalIgnoreCase
	)
}
