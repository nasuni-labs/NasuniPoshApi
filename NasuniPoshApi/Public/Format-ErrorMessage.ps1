function Format-ErrorMessage {
	<#
	.SYNOPSIS
		Formats error messages in a standardized, concise format.

	.DESCRIPTION
		Creates consistent error messages with the format:
		  "{Action} failed ({context}): {RootError} (API: {detail})"

		Context is shown as abbreviated key=value pairs, limited to
		3 items. This function is maximally defensive -- it will not
		throw exceptions even if error processing fails internally.

	.PARAMETER Action
		Short action description (e.g., "Get token", "Create share").

	.PARAMETER Context
		Optional hashtable of identifying context
		(e.g., @{ShareName='X'; VolumeGuid='Y'}).

	.PARAMETER Exception
		The exception object to extract error information from.
		Optional for validation-style errors where no exception
		exists; when omitted the message uses the context alone.

	.EXAMPLE
		Format-ErrorMessage -Action "Get token" `
			-Context @{user='admin'; host='nmc.example.com'} `
			-Exception $_

		Returns:
		"Get token failed (user: admin, host: nmc.example.com): Connection timeout"

	.EXAMPLE
		Format-ErrorMessage -Action "FolderDepth scan" `
			-Context @{host='filer01'; reason='No valid share found'}

		Returns:
		"FolderDepth scan failed (host: filer01, reason: No valid share found)"

	.OUTPUTS
		System.String
		A formatted error message. Always returns a value; never
		throws.

	.NOTES
		This function is the single entry point for error formatting
		in the module. It calls Get-RootErrorMessage to unwrap nested
		exception chains and Get-ApiMessage to extract API
		response body details. HTML response bodies are omitted
		or replaced so filer UI and generic HTTPS error pages
		do not appear in user-facing errors. NMC operations
		ask the caller to verify the host is a valid Nasuni
		Management Console (NMC). A Nasuni Edge Appliance
		(NEA) is not valid for those operations. Data API
		operations ask the caller to verify the host is a
		valid NEA.

		Abbreviated context keys:
		  volumeguid -> vol, filerserialnumber -> fil,
		  sharename -> share, hostname -> host, username -> user

	.LINK
		Get-RootErrorMessage

	.LINK
		Get-ApiMessage
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		[string]$Action,

		[Parameter(Position = 2)]
		[hashtable]$Context,

		[Parameter(Position = 3)]
		$Exception
	)

	$FnName = $MyInvocation.MyCommand.Name

	try {
		#region Extract root error message

		$RootError = ""

		$ApiType = $null
		if ($Context -and $Context['type']) {
			$ApiType = [string]$Context['type']
		}

		if ($null -ne $Exception) {
			try {
				$RootError = Get-RootErrorMessage `
					-Exception $Exception `
					-ApiType $ApiType
			} catch {
				Write-Debug (
					"${FnName}: Get-RootErrorMessage " +
					"failed: $($_.Exception.Message)"
				)
				try {
					if ($Exception -is [System.Exception]) {
						$RootError = $Exception.Message
					} elseif ($Exception.Exception) {
						$RootError =
							$Exception.Exception.Message
					} else {
						$RootError = [string]$Exception
					}
				} catch {
					$RootError =
						"Error occurred (unable to extract details)"
				}
			}

			if ([string]::IsNullOrWhiteSpace($RootError)) {
				$RootError = "Unknown error"
			}

			$HtmlMarker =
				$script:ModuleConstants.HtmlResponseMarker
			if (-not $HtmlMarker) {
				$HtmlMarker =
					'The response was HTML, not JSON.'
			}
			# Match with or without trailing period.
			$HtmlMarkerPattern =
				[regex]::Escape($HtmlMarker.TrimEnd('.'))

			$HasHtmlBody = $false
			if (Test-HtmlResponseBody $RootError) {
				$HasHtmlBody = $true
			} elseif ($RootError -match $HtmlMarkerPattern) {
				$HasHtmlBody = $true
			} else {
				$DetailsMessage = Get-ErrorDetailsMessage $Exception
				if (Test-HtmlResponseBody $DetailsMessage) {
					$HasHtmlBody = $true
				}
			}

			# Invoke-NasuniRestMethod copies ErrorDetails onto
			# ApiResponseBody and rethrows the Exception. The
			# caller's ErrorRecord often has empty ErrorDetails.
			if (-not $HasHtmlBody) {
				$CheckEx = $Exception
				if ($Exception.PSObject.Properties['Exception'] -and
					$Exception.Exception) {
					$CheckEx = $Exception.Exception
				}
				while ($CheckEx) {
					if ($CheckEx.PSObject.Properties[
						'ApiResponseBody']) {
						if (Test-HtmlResponseBody (
							$CheckEx.ApiResponseBody)) {
							$HasHtmlBody = $true
						}
						break
					}
					if ($CheckEx.PSObject.Properties[
						'InnerException']) {
						$CheckEx = $CheckEx.InnerException
					} else {
						break
					}
				}
			}

			if ($HasHtmlBody) {
				$HtmlNotice =
					Get-HtmlHostErrorMessage $ApiType
				# Intentional: log type only, not HTML body text.
				Write-Debug (
					"${FnName}: Applying HTML host " +
					"notice (type: $ApiType)."
				)
				$ReplaceEntirely = $false
				if (Test-HtmlResponseBody $RootError) {
					$ReplaceEntirely = $true
				} elseif ($RootError -match $HtmlMarkerPattern) {
					$ReplaceEntirely = $true
				}
				if ($ReplaceEntirely) {
					$RootError = $HtmlNotice
				} else {
					$RootError =
						"$RootError $HtmlNotice"
				}
			}
		}

		#endregion

		#region Extract API failure (optional)

		$ApiMessage = $null
		if ($null -ne $Exception) {
			try {
				$ApiMessage = Get-ApiMessage $Exception
			} catch {
				Write-Debug (
					"${FnName}: Get-ApiMessage " +
					"failed: $($_.Exception.Message)"
				)
			}
		}

		#endregion

		#region Build context string

		$ContextStr = ""
		try {
			if ($Context -and $Context.Count -gt 0) {
				$KeyAbbreviations = @{
					volumeguid         = 'vol'
					volumeguid_        = 'vol'
					filerserialnumber  = 'fil'
					filerserial_number = 'fil'
					sharename          = 'share'
					hostname           = 'host'
					username           = 'user'
					path               = 'path'
				}

				$ContextPairs = New-Object System.Collections.Generic.List[string]
				foreach ($Key in $Context.Keys) {
					try {
						$Value = $Context[$Key]
						if ($null -eq $Value -or $Value -eq "") {
							continue
						}

						$DisplayValue = [string]$Value
						$KeyLower = ([string]$Key).ToLower()
						# type selects NMC vs DataAPI HTML
						# wording; do not show it to callers.
						if ($KeyLower -eq 'type') {
							continue
						}
						if ($KeyLower -ne 'reason' -and
							$DisplayValue.Length -gt 80) {
							Write-Debug (
								"${FnName}: Truncated context " +
								"value for '${Key}': $DisplayValue"
							)
							$DisplayValue =
								$DisplayValue.Substring(0, 80) +
								"..."
						}

						$DisplayKey =
							$KeyAbbreviations[$KeyLower]
						if (-not $DisplayKey) {
							$DisplayKey = $KeyLower
						}

						if ($DisplayKey -and $DisplayValue) {
							$null = $ContextPairs.Add(
								"${DisplayKey}: $DisplayValue")
						}
					} catch {
						Write-Debug (
							"${FnName}: Skipped context " +
							"key '${Key}': " +
							"$($_.Exception.Message)"
						)
						continue
					}
				}

				if ($ContextPairs.Count -gt 0) {
					if ($ContextPairs.Count -gt 3) {
						Write-Debug (
							"${FnName}: Context limited " +
							"to 3 of " +
							"$($ContextPairs.Count) pairs"
						)
						$ContextPairs = $ContextPairs[0..2]
					}
					$ContextStr = " (" +
						($ContextPairs -join ", ") + ")"
				}
			}
		} catch {
			Write-Debug (
				"${FnName}: Context processing " +
				"failed: $($_.Exception.Message)"
			)
			$ContextStr = ""
		}

		#endregion

		#region Assemble final message

		if ($RootError) {
			$ErrorMessage =
				"$Action failed${ContextStr}: $RootError"
		} else {
			$ErrorMessage = "$Action failed${ContextStr}"
		}

		try {
			if ($ApiMessage -and
				-not [string]::IsNullOrWhiteSpace($ApiMessage)) {
				if (Test-HtmlResponseBody $ApiMessage) {
					Write-Debug (
						"${FnName}: Omitting HTML API " +
						"message (length $($ApiMessage.Length))."
					)
				} else {
					$RootStr = [string]$RootError
					if ($RootStr -notmatch '\(API Message:' -and
						$RootStr -notmatch '\(API:') {
						$ErrorMessage += " (API: $ApiMessage)"
					}
				}
			}
		} catch {
			Write-Debug (
				"${FnName}: API failure append " +
				"failed: $($_.Exception.Message)"
			)
		}

		return $ErrorMessage

		#endregion
	} catch {
		Write-Debug (
			"${FnName}: Outer catch: " +
			"$($_.Exception.Message)"
		)
		try {
			$BasicError = ""
			if ($Exception -is [System.Exception]) {
				$BasicError = $Exception.Message
			} elseif ($Exception) {
				$BasicError = [string]$Exception
			} else {
				$BasicError = "Unknown error"
			}
			return "$Action failed: $BasicError"
		} catch {
			return "$Action failed: Error formatting failed"
		}
	}
}
