function Get-RootErrorMessage {
	<#
	.SYNOPSIS
		Extracts the root error from nested exception chains.

	.DESCRIPTION
		When errors are caught and re-wrapped at multiple levels,
		messages become excessively long and duplicated. This
		function walks the InnerException chain, filters out known
		wrapper patterns, and iteratively strips wrapper prefixes
		to extract the original root cause.

		Information stripped during unwrapping is emitted via
		Write-Debug so it remains visible during -Debug sessions.
		HTML response bodies (NEA filer UI or other HTML pages)
		are replaced with a message that the host did not
		respond as a Nasuni Management Console (NMC). The
		message asks the caller to verify the host is a valid
		NMC. A Nasuni Edge Appliance (NEA) is not valid for
		that operation.

	.PARAMETER Exception
		The exception object or error record to process.

	.PARAMETER ApiType
		NMC or DataAPI. Selects HTML-host replacement wording.
		When omitted, NMC wording is used.

	.EXAMPLE
		Get-RootErrorMessage $_

		Extracts the root error from the current exception.

	.OUTPUTS
		System.String - The unwrapped root error message.

	.NOTES
		The wrapper pattern list covers the standardized format
		("X failed (context): error") and .NET framework wrappers.
		HTML body text is omitted from Write-Debug on purpose
		so filer UI pages are not dumped into debug output.
		Only the omitted body length is logged.

	.LINK
		Format-ErrorMessage
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		$Exception,

		[Parameter(Position = 2)]
		[string]$ApiType
	)

	$FnName = $MyInvocation.MyCommand.Name

	#region Collect messages from exception chain

	$CurrentException = $null
	if ($Exception -is [System.Exception]) {
		$CurrentException = $Exception
	} elseif ($Exception.Exception) {
		$CurrentException = $Exception.Exception
	}

	$ExceptionMessages = New-Object System.Collections.Generic.List[string]
	$TempException = $CurrentException
	while ($TempException) {
		if ($TempException.Message -and
			-not [string]::IsNullOrWhiteSpace(
				$TempException.Message)) {
			$null = $ExceptionMessages.Add($TempException.Message)
		}
		$TempException = $TempException.InnerException
	}

	$HtmlReplacement = Get-HtmlHostErrorMessage $ApiType
	foreach ($Msg in $ExceptionMessages) {
		if (Test-HtmlResponseBody $Msg) {
			# Intentional: log length only, not HTML body text.
			Write-Debug (
				"${FnName}: Replacing HTML exception " +
				"message (length $($Msg.Length))."
			)
			return $HtmlReplacement
		}
	}

	#endregion

	#region Filter wrapper messages from real errors

	# A "real" error is substantial (>= 10 chars) and does not
	# match known wrapper prefixes.
	$RealErrorMessages = New-Object System.Collections.Generic.List[string]
	$WrapperFilter =
		'^(.*failed\s*\([^)]+\)' +
		'|The remote server returned an error)'

	foreach ($Msg in $ExceptionMessages) {
		$IsWrapper = $Msg -match $WrapperFilter
		$IsSubstantial = $Msg.Length -ge 10

		if ($IsSubstantial -and -not $IsWrapper) {
			$null = $RealErrorMessages.Add($Msg)
		} elseif ($IsWrapper) {
			Write-Debug "${FnName}: Filtered wrapper: $Msg"
		}
	}

	#endregion

	#region Select best message

	$Message = $null
	if ($ExceptionMessages.Count -eq 0) {
		$Message = [string]$Exception
	} elseif ($RealErrorMessages.Count -eq 0) {
		# All messages were wrappers; use the first one
		$Message = $ExceptionMessages[0]
	} elseif ($RealErrorMessages.Count -eq 1) {
		$Message = $RealErrorMessages[0]
	} else {
		# Show the error chain: outer -> inner
		$Message = $RealErrorMessages -join ' -> '
	}

	if ([string]::IsNullOrWhiteSpace($Message)) {
		return $Message
	}

	#endregion

	#region Preserve API failure tag

	$ApiFailureMessage = $null
	if ($Message -match '^(.*?)\s*\(API Message: ''([^'']+)''\)\s*$') {
		$Message = $Matches[1].TrimEnd()
		$ApiFailureMessage = $Matches[2]
	}

	#endregion

	#region Strip wrapper prefixes iteratively

	$WrapperPatterns = @(
		# Standardized: "X failed (context): error"
		'^[^:]+ failed\s*\([^)]*\):\s*(.+)$',
		# .NET: remote server wrapper
		'^The remote server returned an error:\s*(.+)$'
	)

	$MaxIterations = 20
	$Iteration = 0
	$PreviousMessage = ""
	$CurrentMessage = $Message.Trim()

	while ($PreviousMessage -ne $CurrentMessage -and
		$Iteration -lt $MaxIterations) {
		$PreviousMessage = $CurrentMessage
		$Iteration++

		foreach ($Pattern in $WrapperPatterns) {
			if ($CurrentMessage -match $Pattern) {
				Write-Debug (
					"${FnName}: Stripped wrapper " +
					"layer ${Iteration}: " +
					"$PreviousMessage"
				)
				$CurrentMessage = $Matches[1].Trim()
				break
			}
		}
	}

	#endregion

	#region Smart extraction fallback

	# If wrapper patterns remain after iterative stripping, split
	# on ": " and work backward to find the first segment that
	# contains error keywords (not a wrapper).
	$WrapperStartPattern =
		'^(.*failed\s*\([^)]+\)' +
		'|The remote server returned an error)'

	$StillWrapped =
		($CurrentMessage -match ':\s*') -and
		($CurrentMessage -match $WrapperStartPattern)

	if ($StillWrapped) {
		$Segments = $CurrentMessage -split ':\s+'
		if ($Segments.Count -gt 1) {
			$ErrorKeywords = @(
				'connection', 'timeout', 'exception',
				'error', 'failed', 'closed', 'trust',
				'SSL', 'TLS', 'certificate',
				'authentication', 'authorization',
				'not found', 'unauthorized', 'forbidden'
			)

			for ($i = $Segments.Count - 1; $i -ge 0; $i--) {
				$Seg = $Segments[$i].Trim()
				if ($Seg.Length -eq 0) { continue }

				$HasKeyword = $false
				foreach ($Kw in $ErrorKeywords) {
					$Escaped = [regex]::Escape($Kw)
					if ($Seg -match $Escaped) {
						$HasKeyword = $true
						break
					}
				}

				$IsWrapperSeg =
					$Seg -match $WrapperStartPattern
				if ($HasKeyword -and -not $IsWrapperSeg) {
					$EndIdx = $Segments.Count - 1
					$Rebuilt = (
						$Segments[$i..$EndIdx] -join ': '
					).Trim()
					if ($Rebuilt.Length -lt
						$CurrentMessage.Length) {
						Write-Debug (
							"${FnName}: Smart extraction " +
							"discarded prefix from: " +
							"$CurrentMessage"
						)
						$CurrentMessage = $Rebuilt
					}
					break
				}
			}
		}
	}

	#endregion

	#region Return result

	if (Test-HtmlResponseBody $CurrentMessage) {
		Write-Debug (
			"${FnName}: Replacing HTML root message " +
			"(length $($CurrentMessage.Length))."
		)
		return $HtmlReplacement
	}

	if ($ApiFailureMessage) {
		if (Test-HtmlResponseBody $ApiFailureMessage) {
			return $HtmlReplacement
		}
		return (
			"$CurrentMessage " +
			"(API Message: '$ApiFailureMessage')"
		)
	}

	return $CurrentMessage

	#endregion
}
