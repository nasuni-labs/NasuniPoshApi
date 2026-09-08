function Write-ImportInteractiveSelection {
	<#
	.SYNOPSIS
		Logs the operator's Interactive import selection to Verbose and Debug.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		$SelectedRows,

		[Parameter(Mandatory = $true)]
		[int]$Count,

		[Parameter()]
		[string]$Label = 'row'
	)

	Write-Verbose (
		"Interactive import selected $Count $Label" +
		$(if ($Count -ne 1) { 's' } else { '' }) + '.'
	)
	if ($Count -gt 0) {
		Write-Debug ($SelectedRows | Format-List | Out-String)
	}
}
