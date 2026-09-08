function Test-HtmlResponseBody {
	<#
	.SYNOPSIS
		Returns true when text looks like an HTML page, not NMC
		API JSON.

	.DESCRIPTION
		Used by Get-ApiMessage and Get-RootErrorMessage so filer
		and generic HTML error pages are not shown as the
		user-facing API error. JSON ErrorResponse bodies are
		not HTML, including a description of 404 Page Not Found.
		Matches common HTML signatures from an NEA 404 page and
		from other HTTPS hosts.

	.PARAMETER Text
		Response body or exception message to inspect.

	.OUTPUTS
		System.Boolean
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[AllowNull()]
		[AllowEmptyString()]
		[string]$Text
	)

	if ([string]::IsNullOrWhiteSpace($Text)) {
		return $false
	}

	$Trimmed = $Text.TrimStart()
	# JSON object or array. Filer mustache templates start with
	# "{{" and are not JSON.
	if (-not $Trimmed.StartsWith('{{') -and
		($Trimmed.StartsWith('{') -or $Trimmed.StartsWith('['))) {
		return $false
	}

	if ($Text -match '(?i)<!DOCTYPE\s+html') {
		return $true
	}
	if ($Text -match '(?i)<html[\s>]') {
		return $true
	}
	if ($Text -match '(?i)</html>') {
		return $true
	}
	if ($Text -match '(?i)404 Page Not Found') {
		return $true
	}
	if ($Text -match '(?i)Nasuni Filer user interface') {
		return $true
	}
	if ($Text -match '\{\{#') {
		return $true
	}

	return $false
}
