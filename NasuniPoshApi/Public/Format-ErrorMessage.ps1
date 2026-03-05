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
		response body details.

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

		if ($null -ne $Exception) {
			try {
				$RootError = Get-RootErrorMessage $Exception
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
				$RootStr = [string]$RootError
				if ($RootStr -notmatch '\(API Message:' -and
					$RootStr -notmatch '\(API:') {
					$ErrorMessage += " (API: $ApiMessage)"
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
