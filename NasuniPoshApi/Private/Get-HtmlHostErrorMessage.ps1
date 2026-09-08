function Get-HtmlHostErrorMessage {
	<#
	.SYNOPSIS
		Returns the user-facing message when a host returned HTML
		instead of API JSON.

	.DESCRIPTION
		Nasuni Management Console (NMC) operations tell the
		caller to verify the host is a valid NMC. A Nasuni Edge
		Appliance (NEA) is not valid for those operations. Data
		API operations tell the caller to verify the host is a
		valid NEA.

	.PARAMETER ApiType
		NMC or DataAPI. When omitted or any other value, the
		NMC wording is used. Comparison is case-insensitive.

	.OUTPUTS
		System.String
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$ApiType
	)

	$HtmlPart = $script:ModuleConstants.HtmlResponseMarker
	if (-not $HtmlPart) {
		$HtmlPart = 'The response was HTML, not JSON.'
	}

	if ($ApiType -ieq 'DataAPI') {
		return (
			'The host did not respond as a Nasuni Data API. ' +
			"$HtmlPart " +
			'Verify that the host provided is a valid ' +
			'Nasuni Edge Appliance (NEA).'
		)
	}

	return (
		'The host did not respond as a Nasuni Management ' +
		'Console (NMC). ' +
		"$HtmlPart " +
		'Verify that the host provided is a valid NMC. ' +
		'A Nasuni Edge Appliance (NEA) is not valid for ' +
		'this operation.'
	)
}
