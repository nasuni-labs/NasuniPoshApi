function ConvertTo-EncodedPathSegments {
	<#
	.SYNOPSIS
		URL-encodes each segment of a forward-slash-delimited path.

	.DESCRIPTION
		Splits the path by forward slash, percent-encodes each
		non-empty segment with [System.Uri]::EscapeDataString(),
		and rejoins with forward slashes. Preserves leading and
		trailing slashes. The API spec requires path parameters
		to be "URL-encoded" (RFC 3986).

	.PARAMETER Path
		A forward-slash-delimited path whose segments may contain
		characters that require percent-encoding (spaces,
		parentheses, #, ?, %, etc.). Backslash normalization
		should be done before calling this function.

	.OUTPUTS
		System.String. The path with each segment percent-encoded.
	#>

	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$Path
	)

	$Segments = $Path.Split('/')
	$Encoded = ($Segments | ForEach-Object {
		if ($_.Length -gt 0) {
			$EncodedSegment = [System.Uri]::EscapeDataString($_)
			# .NET Framework EscapeDataString leaves RFC 3986
			# sub-delims "(" and ")" unencoded. PowerShell 7
			# encodes them. Encode both so path segments match
			# the API spec on every supported runtime.
			$EncodedSegment.Replace('(', '%28').Replace(')', '%29')
		} else {
			$_
		}
	}) -join '/'
	return $Encoded
}
