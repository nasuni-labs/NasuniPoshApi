function Get-CsvCell {
	<#
	.SYNOPSIS
		Returns a trimmed CSV cell, or $null when the column is missing
		or blank.
	#>
	[CmdletBinding()]
	param (
		$Row,

		[Parameter(Mandatory = $true)]
		[string]$Name
	)

	$Prop = $Row.PSObject.Properties[$Name]
	if (-not $Prop) {
		return $null
	}
	$Text = [string]$Prop.Value
	if ($Text.Trim() -eq '') {
		return $null
	}
	return $Text.Trim()
}
