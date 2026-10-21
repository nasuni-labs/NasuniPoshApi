function Get-ErrorHttpStatusCode {
	<#
	.SYNOPSIS
		Reads an HTTP status code from an error or exception.

	.DESCRIPTION
		Walks the error record, its exception, and inner exceptions.
		Returns a status from an HttpStatusCode note property or
		from Response.StatusCode. Returns nothing when no status
		is present.

	.PARAMETER ErrorObject
		The error record, exception, or mock from a failed call.

	.OUTPUTS
		System.Int32
		The HTTP status code. Nothing when the error has no status.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		$ErrorObject
	)

	if ($null -eq $ErrorObject) {
		return
	}

	$Pending = New-Object System.Collections.Generic.Queue[object]
	$Pending.Enqueue($ErrorObject)
	$Seen = 0

	while ($Pending.Count -gt 0 -and $Seen -lt 20) {
		$Current = $Pending.Dequeue()
		$Seen++
		if ($null -eq $Current) {
			continue
		}

		$Code = $null
		if ($Current.PSObject.Properties['HttpStatusCode']) {
			$Code = $Current.HttpStatusCode
		}
		if ($null -eq $Code -and
			$Current.PSObject.Properties['Response'] -and
			$Current.Response -and
			$Current.Response.PSObject.Properties['StatusCode']) {
			$Code = $Current.Response.StatusCode
		}
		if ($null -ne $Code -and "$Code" -ne '') {
			try {
				return [int]$Code
			} catch {
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"Status '$Code' is not an HTTP code."
				)
			}
		}

		if ($Current.PSObject.Properties['Exception'] -and
			$Current.Exception -and
			-not [object]::ReferenceEquals($Current.Exception, $Current)) {
			$Pending.Enqueue($Current.Exception)
		}
		if ($Current.PSObject.Properties['InnerException'] -and
			$Current.InnerException -and
			-not [object]::ReferenceEquals(
				$Current.InnerException, $Current)) {
			$Pending.Enqueue($Current.InnerException)
		}
	}
}
