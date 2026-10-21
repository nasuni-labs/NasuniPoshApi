function Wait-ApiResult {
	<#
	.SYNOPSIS
		Polls the NMC message endpoint until a write is confirmed or times out.

	.DESCRIPTION
		All NMC API writes (POST, PATCH, DELETE) are non-blocking. The
		NMC returns a message object immediately with status "pending". This
		function polls the message's self-link URL until the status changes
		to "synced" or "failure", or until the timeout is exceeded.

		The first poll is delayed by InitialDelayMs (default 1250ms) to avoid
		wasting polls before the NEA can physically complete. When
		InitialDelayMs meets or exceeds the WarnAfterSeconds threshold, an
		immediate warning tells the operator the expected minimum wait time.
		When InitialDelayMs is shorter, a delayed warning fires if polling
		exceeds WarnAfterSeconds. Both paths produce a green completion
		confirmation on success. Subsequent polls use
		exponential backoff with intervals computed to fill the remaining
		time budget exactly. The base interval is:

		    b = (TimeoutSeconds - InitialDelayMs/1000) / (2^MaxRetries - 1)

		When MaxBaseIntervalMs is set, b is capped so that early polls stay
		tight in the expected completion window while the exponential growth
		still covers the long tail:

		    b = min(b, MaxBaseIntervalMs / 1000)

		With MaxRetries = 8, delays land the last scheduled retry at the
		timeout boundary (or sooner when capped). After each poll, actual
		elapsed time is checked and the next delay is capped to the
		remaining budget. If any time remains after the retry loop, one
		final poll is guaranteed at the timeout boundary.

		The NMC API documents that synced messages have an expiration_time
		after which they are removed from the messages list. If a poll
		returns 404, the message likely completed and was purged (only
		synced messages expire; failure messages persist). When a
		ResourceUri is available, a verification GET confirms the
		operation succeeded. The raw resource data is returned in the
		result's .resource property so callers can reuse it for PassThru
		output.

	.PARAMETER Response
		The response object from a write call to Invoke-NasuniRestMethod.
		Must contain a message.links.self.href property.

	.PARAMETER NmcHostname
		NMC hostname for authentication on the polling GET request.

	.PARAMETER UserName
		Username for API authentication.

	.PARAMETER Password
		Password for API authentication.

	.PARAMETER TimeoutSeconds
		Maximum time to wait for the operation to complete. Default 30.

	.PARAMETER InitialDelayMs
		Delay before the first poll attempt, in milliseconds. Default 1250.
		Tuned per operation type using the formula:
		Max(500, Floor(MinIdealSync * 800)), where MinIdealSync is the
		minimum observed sync time in the ideal environment. Any poll fired
		before this value is guaranteed waste in every environment.

	.PARAMETER Action
		Human-readable description of the operation for log and error messages
		(e.g., "Share 'MyShare' creation").

	.PARAMETER WarnAfterSeconds
		Threshold for slow-operation warnings. Default 0 (disabled).
		Asynchronous-by-default callers pass 30.

		Two warning paths, depending on InitialDelayMs:

		- InitialDelayMs >= WarnAfterSeconds * 1000: an immediate warning
		  fires before the initial delay, telling the operator the operation
		  is expected to take at least N seconds.
		- InitialDelayMs < WarnAfterSeconds * 1000: a delayed warning fires
		  when elapsed time exceeds WarnAfterSeconds, indicating the
		  operation is taking longer than expected.

		Both paths set SlowWarningEmitted, which triggers a green completion
		confirmation via Write-HostMessage when the operation finishes.

	.PARAMETER MaxBaseIntervalMs
		Optional cap on the computed base interval, in milliseconds. When set,
		early backoff intervals stay tight in the expected completion window
		while exponential growth still covers the long tail. Default 0
		(unlimited -- base interval is derived purely from the timeout).

	.PARAMETER ResourceUri
		Optional full URL of the resource being operated on. Used to verify
		the operation completed when the message endpoint returns 404 (message
		expired). Set-* callers pass the same URI they used for the PATCH.

	.OUTPUTS
		PSObject - The message object when status is "synced", or a synthetic
		object with status "synced" and a .resource property when verified
		via resource GET after message expiration.
		$null - On failure or timeout (Write-Error is called before returning).
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[PSObject]$Response,

		[Parameter(Mandatory)]
		[string]$NmcHostname,

		[Parameter(Mandatory)]
		[string]$UserName,

		[Parameter(Mandatory)]
		[string]$Password,

		[ValidateRange(1, 600)]
		[int]$TimeoutSeconds = 30,

		[int]$InitialDelayMs = 1250,

		[Parameter(Mandatory)]
		[string]$Action,

		[int]$WarnAfterSeconds = 0,

		[int]$MaxBaseIntervalMs = 0,

		[string]$ResourceUri,

		[string]$FunctionName
	)

	$FnName = $MyInvocation.MyCommand.Name

	# Follow the link the NMC returned. Rebuilding it, or
	# requiring its host to match the caller host, treats an
	# IP and a hostname as different appliances and drops the
	# status read. The NMC already holds the credential from
	# sign-in.
	$MessageUrl = $Response.message.links.self.href
	if (-not $MessageUrl) {
		Write-Debug (
			"${FnName}: $Action - Response did not " +
			"contain a message URL."
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action $Action `
			-Context @{
				reason = 'Response did not contain a message URL'
			}
		Write-Error $ErrorMessage
		return $null
	}

	$MaxRetries   = 8
	$InitialSec   = $InitialDelayMs / 1000
	$BaseInterval = ($TimeoutSeconds - $InitialSec) /
		([Math]::Pow(2, $MaxRetries) - 1)
	if ($MaxBaseIntervalMs -gt 0) {
		$BaseInterval = [Math]::Min(
			$BaseInterval, $MaxBaseIntervalMs / 1000)
	}

	$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
	$SlowWarningEmitted = $false
	$PriorPending = $false
	$PollCount = 0

	$AppliedResourceUrl =
		$Response.message.links.applied_resource.href

	$InitialDelaySec = [Math]::Ceiling($InitialDelayMs / 1000)
	if ($WarnAfterSeconds -gt 0 -and
		$InitialDelayMs -ge ($WarnAfterSeconds * 1000)) {
		Write-Warning (
			"$Action is expected to take at least " +
			"$InitialDelaySec seconds. " +
			"Will continue waiting up to " +
			"$TimeoutSeconds seconds total. Use " +
			"-VerifyTimeoutSeconds to adjust the limit."
		)
		$SlowWarningEmitted = $true
	}

	Start-Sleep -Milliseconds $InitialDelayMs

	$GetParams = @{
		Hostname    = $NmcHostname
		UserName    = $UserName
		Password    = $Password
		Uri         = $MessageUrl
		Method      = 'Get'
		ErrorAction = 'Stop'
	}

	for ($Attempt = 0; $Attempt -le $MaxRetries; $Attempt++) {
		$PollCount++

		try {
			$Message = Invoke-NasuniRestMethod @GetParams
		} catch {
			Write-Debug (
				"${FnName}: Poll error: " +
				"$($_.Exception.Message)"
			)
			if ("$_" -match '\(404\)') {
				$ExpiryResult = Confirm-ResourceAfterExpiry `
					-FnName $FnName `
					-Action $Action `
					-NmcHostname $NmcHostname `
					-UserName $UserName `
					-Password $Password `
					-ResourceUri $ResourceUri `
					-AppliedResourceUrl $AppliedResourceUrl `
					-PriorPending $PriorPending `
					-OriginalError $_

				if ($null -ne $ExpiryResult) {
					$ElapsedSec = [Math]::Round(
						$Stopwatch.Elapsed.TotalSeconds, 3)
					$null = $script:SyncTimingSamples.Add(
						[PSCustomObject]@{
							Function       = $FunctionName
							Action         = $Action
							ElapsedSeconds = $ElapsedSec
							PollCount      = $PollCount
							Timestamp      = [DateTime]::UtcNow
						})
					$SampleCap =
						$script:ModuleConstants.SyncTimingSampleCap
					$Excess =
						$script:SyncTimingSamples.Count - $SampleCap
					if ($Excess -gt 0) {
						$script:SyncTimingSamples.RemoveRange(
							0, $Excess)
					}
					Write-Debug (
						"${FnName}: $Action synced in " +
						"${ElapsedSec}s ($PollCount poll(s))."
					)

					if ($SlowWarningEmitted) {
						Write-HostMessage (
							"$Action completed successfully " +
							"($([Math]::Round($ElapsedSec, 1))s)."
						) -ForegroundColor Green
					}
				}
				return $ExpiryResult
			}
			throw
		}

		switch ($Message.status) {
			'synced' {
				$ElapsedSec = [Math]::Round(
					$Stopwatch.Elapsed.TotalSeconds, 3)
				$null = $script:SyncTimingSamples.Add(
					[PSCustomObject]@{
						Function       = $FunctionName
						Action         = $Action
						ElapsedSeconds = $ElapsedSec
						PollCount      = $PollCount
						Timestamp      = [DateTime]::UtcNow
					})
				$SampleCap =
					$script:ModuleConstants.SyncTimingSampleCap
				$Excess =
					$script:SyncTimingSamples.Count - $SampleCap
				if ($Excess -gt 0) {
					$script:SyncTimingSamples.RemoveRange(
						0, $Excess)
				}
				Write-Debug (
					"${FnName}: $Action synced in " +
					"${ElapsedSec}s ($PollCount poll(s))."
				)

				if ($SlowWarningEmitted) {
					Write-HostMessage (
						"$Action completed successfully " +
						"($([Math]::Round($ElapsedSec, 1))s)."
					) -ForegroundColor Green
				}
				Write-Verbose "$Action confirmed (synced)."
				return $Message
			}
			'failure' {
				Write-Debug (
					"${FnName}: $Action status " +
					"'failure' - description: " +
					"$($Message.error.description), " +
					"code: $($Message.error.code)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action $Action `
					-Context @{
						reason = $Message.error.description
						code   = $Message.error.code
					}
				Write-Error $ErrorMessage
				$DiagParams = @{
					NmcHostname       = $NmcHostname
					UserName          = $UserName
					Password          = $Password
					FilerSerialNumber = $Message.filer_serial_number
					ExcludeMessageId  = $Message.id
				}
				$DiagSummary =
					Get-FailedMessageSummary @DiagParams
				if ($DiagSummary) {
					Write-Debug (
						"${FnName}: $DiagSummary"
					)
				}
				return $null
			}
		}

		$PriorPending = $true

		if ($Message.links.applied_resource.href) {
			$AppliedResourceUrl =
				$Message.links.applied_resource.href
		}

		if ($Attempt -eq $MaxRetries) { break }

		$Remaining = $TimeoutSeconds -
			$Stopwatch.Elapsed.TotalSeconds
		if ($Remaining -le 0) { break }

		$PlannedDelay = $BaseInterval *
			[Math]::Pow(2, $Attempt)
		$Delay = [Math]::Min($PlannedDelay, $Remaining)

		if ($WarnAfterSeconds -gt 0 -and
			-not $SlowWarningEmitted -and
			$Stopwatch.Elapsed.TotalSeconds -ge $WarnAfterSeconds) {
			Write-Warning (
				"$Action verification is taking longer " +
				"than $WarnAfterSeconds seconds. " +
				"Will continue waiting up to " +
				"$TimeoutSeconds seconds total. Use " +
				"-VerifyTimeoutSeconds to adjust the limit."
			)
			$SlowWarningEmitted = $true
		}

		Write-Debug (
			"$Action still pending " +
			"(attempt $($Attempt + 1), retrying in " +
			"$([Math]::Round($Delay, 1))s)..."
		)
		$SleepMs = [Math]::Max(0, [int]($Delay * 1000))
		Start-Sleep -Milliseconds $SleepMs
	}

	$Remaining = $TimeoutSeconds -
		$Stopwatch.Elapsed.TotalSeconds
	if ($Remaining -gt 0) {
		Write-Debug (
			"$Action still pending. Final attempt in " +
			"$([Math]::Round($Remaining, 1))s..."
		)
		$SleepMs = [Math]::Max(0, [int]($Remaining * 1000))
		Start-Sleep -Milliseconds $SleepMs

		$PollCount++

		try {
			$Message = Invoke-NasuniRestMethod @GetParams
		} catch {
			Write-Debug (
				"${FnName}: Final poll error: " +
				"$($_.Exception.Message)"
			)
			if ("$_" -match '\(404\)') {
				$ExpiryResult = Confirm-ResourceAfterExpiry `
					-FnName $FnName `
					-Action $Action `
					-NmcHostname $NmcHostname `
					-UserName $UserName `
					-Password $Password `
					-ResourceUri $ResourceUri `
					-AppliedResourceUrl $AppliedResourceUrl `
					-PriorPending $PriorPending `
					-OriginalError $_

				if ($null -ne $ExpiryResult) {
					$ElapsedSec = [Math]::Round(
						$Stopwatch.Elapsed.TotalSeconds, 3)
					$null = $script:SyncTimingSamples.Add(
						[PSCustomObject]@{
							Function       = $FunctionName
							Action         = $Action
							ElapsedSeconds = $ElapsedSec
							PollCount      = $PollCount
							Timestamp      = [DateTime]::UtcNow
						})
					$SampleCap =
						$script:ModuleConstants.SyncTimingSampleCap
					$Excess =
						$script:SyncTimingSamples.Count - $SampleCap
					if ($Excess -gt 0) {
						$script:SyncTimingSamples.RemoveRange(
							0, $Excess)
					}
					Write-Debug (
						"${FnName}: $Action synced in " +
						"${ElapsedSec}s ($PollCount poll(s))."
					)

					if ($SlowWarningEmitted) {
						Write-HostMessage (
							"$Action completed successfully " +
							"($([Math]::Round($ElapsedSec, 1))s)."
						) -ForegroundColor Green
					}
				}
				return $ExpiryResult
			}
			throw
		}

		switch ($Message.status) {
			'synced' {
				$ElapsedSec = [Math]::Round(
					$Stopwatch.Elapsed.TotalSeconds, 3)
				$null = $script:SyncTimingSamples.Add(
					[PSCustomObject]@{
						Function       = $FunctionName
						Action         = $Action
						ElapsedSeconds = $ElapsedSec
						PollCount      = $PollCount
						Timestamp      = [DateTime]::UtcNow
					})
				$SampleCap =
					$script:ModuleConstants.SyncTimingSampleCap
				$Excess =
					$script:SyncTimingSamples.Count - $SampleCap
				if ($Excess -gt 0) {
					$script:SyncTimingSamples.RemoveRange(
						0, $Excess)
				}
				Write-Debug (
					"${FnName}: $Action synced in " +
					"${ElapsedSec}s ($PollCount poll(s))."
				)

				if ($SlowWarningEmitted) {
					Write-HostMessage (
						"$Action completed successfully " +
						"($([Math]::Round($ElapsedSec, 1))s)."
					) -ForegroundColor Green
				}
				Write-Verbose "$Action confirmed (synced)."
				return $Message
			}
			'failure' {
				Write-Debug (
					"${FnName}: $Action status " +
					"'failure' - description: " +
					"$($Message.error.description), " +
					"code: $($Message.error.code)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action $Action `
					-Context @{
						reason = $Message.error.description
						code   = $Message.error.code
					}
				Write-Error $ErrorMessage
				$DiagParams = @{
					NmcHostname       = $NmcHostname
					UserName          = $UserName
					Password          = $Password
					FilerSerialNumber = $Message.filer_serial_number
					ExcludeMessageId  = $Message.id
				}
				$DiagSummary =
					Get-FailedMessageSummary @DiagParams
				if ($DiagSummary) {
					Write-Debug (
						"${FnName}: $DiagSummary"
					)
				}
				return $null
			}
		}
	}

	$DiagParams = @{
		NmcHostname = $NmcHostname
		UserName    = $UserName
		Password    = $Password
	}
	if ($Message.filer_serial_number) {
		$DiagParams['FilerSerialNumber'] =
			$Message.filer_serial_number
	}
	$DiagSummary = Get-FailedMessageSummary @DiagParams

	Write-Debug (
		"${FnName}: $Action still pending after " +
		"${TimeoutSeconds}s timeout."
	)
	$ErrorContext = @{
		reason = "Still pending after $TimeoutSeconds seconds"
	}
	$ErrorMessage = Format-ErrorMessage `
		-Action $Action `
		-Context $ErrorContext
	Write-Error (
		"$ErrorMessage Check the NMC for status" +
		" and any sync errors."
	)
	if ($DiagSummary) {
		Write-Debug "${FnName}: $DiagSummary"
	}
	return $null
}
