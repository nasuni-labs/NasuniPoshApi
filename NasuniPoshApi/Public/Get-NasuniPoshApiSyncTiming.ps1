function Get-NasuniPoshApiSyncTiming {
	<#
	.SYNOPSIS
		Returns accumulated sync timing samples from the
		current session.

	.DESCRIPTION
		Every successful Wait-ApiResult poll records the
		function name, action description, elapsed seconds,
		poll count, and UTC timestamp in an internal
		accumulator. This function exposes those samples for
		profiling and tuning.

		Samples accumulate across all API writes in the
		current session. Use Clear-NasuniPoshApiSyncTiming to
		reset the accumulator between runs.

	.EXAMPLE
		Get-NasuniPoshApiSyncTiming

		Returns all sync timing samples collected so far.

	.EXAMPLE
		Get-NasuniPoshApiSyncTiming |
			Group-Object Function |
			ForEach-Object {
				[PSCustomObject]@{
					Function = $_.Name
					Count    = $_.Count
					AvgSec   = [Math]::Round(
						($_.Group.ElapsedSeconds |
							Measure-Object -Average).Average, 3)
				}
			}

		Groups timing data by function name with average
		sync time.

	.OUTPUTS
		PSCustomObject with Function, Action, ElapsedSeconds,
		PollCount, and Timestamp properties. Returns nothing
		if no samples have been collected.

	.LINK
		Clear-NasuniPoshApiSyncTiming
	#>
	[CmdletBinding()]
	param ()

	if ($null -eq $script:SyncTimingSamples) {
		$script:SyncTimingSamples = New-Object `
			System.Collections.Generic.List[PSCustomObject]
	}

	$script:SyncTimingSamples
}
