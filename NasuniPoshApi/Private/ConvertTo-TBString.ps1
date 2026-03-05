function ConvertTo-TBString {
	<#
	.SYNOPSIS
		Converts a byte count to a formatted terabyte string.

	.DESCRIPTION
		Divides the input by 1,000,000,000,000 (decimal TB), rounds to
		3 decimal places, and formats with the pattern
		"###,###,###.000". Used for volume report TB columns.

	.PARAMETER Bytes
		Number of bytes to convert.

	.EXAMPLE
		ConvertTo-TBString -Bytes 2500000000000
		# Returns "2.500"

	.OUTPUTS
		String. Formatted TB value (e.g. "1.500").
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		$Bytes
	)

	([Math]::Round($Bytes / 1000000000000, 3)).ToString("###,###,###.000")
}
