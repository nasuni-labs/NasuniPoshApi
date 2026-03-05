function Clear-NasuniPoshApiSyncTiming {
	<#
	.SYNOPSIS
		Clears all accumulated sync timing samples.

	.DESCRIPTION
		Resets the internal sync timing accumulator to an
		empty array. Typically called at the start of a test
		run or profiling session to isolate measurements.

	.EXAMPLE
		Clear-NasuniPoshApiSyncTiming

		Clears all sync timing data collected so far.

	.OUTPUTS
		None.

	.LINK
		Get-NasuniPoshApiSyncTiming
	#>
	[CmdletBinding()]
	param ()

	$Count = 0
	if ($null -ne $script:SyncTimingSamples) {
		$Count = $script:SyncTimingSamples.Count
		$script:SyncTimingSamples.Clear()
	}

	Write-Verbose (
		"$($MyInvocation.MyCommand.Name): Cleared " +
		"$Count sync timing sample(s)."
	)
}
