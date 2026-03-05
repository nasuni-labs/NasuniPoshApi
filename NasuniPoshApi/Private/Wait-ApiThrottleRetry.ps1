function Wait-ApiThrottleRetry {
	<#
	.SYNOPSIS
		Detects HTTP 429 throttle errors and waits before retry.

	.DESCRIPTION
		Examines an error record from a failed Invoke-RestMethod call to
		determine if it is an HTTP 429 (Too Many Requests) response. If so,
		parses the server-prescribed wait time, adds a safety margin, sleeps
		for the total duration, and resets the module's API throttle
		stopwatches so the next request does not add unnecessary delay.

		Wait time is extracted in priority order:
		1. Response body regex: "Expected available in N seconds"
		2. Retry-After response header
		3. Default fallback of 30 seconds

	.PARAMETER ErrorRecord
		The error record from a failed Invoke-RestMethod call.

	.PARAMETER RetryNumber
		The current retry attempt number (1-based).

	.PARAMETER MaxRetries
		The maximum number of retries allowed.

	.OUTPUTS
		System.Boolean
		$true  if the error was a 429 and the wait completed (caller
		       should retry the request).
		$false if the error is not a 429 (caller should re-throw).

	.LINK
		Invoke-NasuniRestMethod
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		$ErrorRecord,

		[Parameter(Mandatory = $true)]
		[int]$RetryNumber,

		[Parameter(Mandatory = $true)]
		[int]$MaxRetries
	)

	$FnName = $MyInvocation.MyCommand.Name

	#region Detect HTTP 429

	$StatusCode = $null
	try {
		if ($ErrorRecord.Exception.Response) {
			$StatusCode = [int]$ErrorRecord.Exception.Response.StatusCode
		}
	} catch {
		Write-Debug "${FnName}: Could not read HTTP status code."
	}

	if ($StatusCode -ne 429) {
		return $false
	}

	#endregion

	#region Parse wait time

	$WaitSeconds = $null

	# Try response body: "Expected available in N seconds"
	try {
		$Body = $null
		if ($ErrorRecord.ErrorDetails -and
			$ErrorRecord.ErrorDetails.Message) {
			$Body = $ErrorRecord.ErrorDetails.Message
		} elseif ($ErrorRecord.Exception.Response) {
			$Stream = $ErrorRecord.Exception.Response.GetResponseStream()
			if ($Stream) {
				if ($Stream.CanSeek) { $Stream.Position = 0 }
				$Reader = New-Object System.IO.StreamReader($Stream)
				$Body = $Reader.ReadToEnd()
				$Reader.Close()
			}
		}

		if ($Body -match
			'Expected available in (\d+\.?\d*)\s*seconds') {
			$WaitSeconds = [math]::Ceiling([double]$Matches[1])
			Write-Debug (
				"${FnName}: API body requested " +
				"$($Matches[1]) second(s)"
			)
		}
	} catch {
		Write-Debug (
			"${FnName}: Body parse failed: " +
			"$($_.Exception.Message)"
		)
	}

	# Try Retry-After header
	if ($null -eq $WaitSeconds) {
		try {
			$RetryAfter =
				$ErrorRecord.Exception.Response.Headers['Retry-After']
			if ($RetryAfter) {
				$WaitSeconds = [math]::Ceiling([double]$RetryAfter)
				Write-Debug (
					"${FnName}: Retry-After header " +
					"requested $RetryAfter second(s)"
				)
			}
		} catch {
			Write-Debug (
				"${FnName}: Retry-After parse failed: " +
				"$($_.Exception.Message)"
			)
		}
	}

	# Fallback default
	if ($null -eq $WaitSeconds -or $WaitSeconds -le 0) {
		$WaitSeconds = 30
		Write-Debug (
			"${FnName}: Using default wait: " +
			"$WaitSeconds seconds"
		)
	}

	#endregion

	#region Wait and reset

	$Margin = $script:ModuleConstants.ThrottleRetryMarginSec
	$TotalWait = $WaitSeconds + $Margin

	Write-Debug (
		"${FnName}: Wait calculation: " +
		"${WaitSeconds}s server + ${Margin}s margin " +
		"= ${TotalWait}s total"
	)

	Write-Warning (
		"API throttled (429). Waiting $TotalWait seconds " +
		"before retry $RetryNumber of ${MaxRetries}..."
	)

	Start-Sleep -Seconds $TotalWait

	$script:NmcGetStopwatch =
		[System.Diagnostics.Stopwatch]::StartNew()
	$script:NmcQmanStopwatch =
		[System.Diagnostics.Stopwatch]::StartNew()

	#endregion

	return $true
}
