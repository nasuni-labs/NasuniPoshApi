function Write-ApiTrace {
	<#
	.SYNOPSIS
		Writes request/response details to the console with
		sensitive values masked.

	.DESCRIPTION
		Centralized trace-output function for API diagnostics.
		Accepts headers, body, response objects, and/or error
		records and writes them to the console in DarkCyan,
		masking:

		- Authorization header values (Token and Basic schemes)
		- Password values in JSON string bodies ("password": "...")
		- Password values in dictionary bodies (key "password")
		- Token values in JSON responses ("token": "...")

		Output is gated by $script:NasuniPoshApiTraceEnabled, controlled
		via Enable-NasuniPoshApiTrace / Disable-NasuniPoshApiTrace.

		Messages are written via Write-HostMessage, which uses
		Write-Information on PS 5.0+ and Write-Host on PS 4.0.

	.PARAMETER Headers
		HTTP header dictionary. Authorization values are masked
		before display.

	.PARAMETER Body
		Request body. Accepts either a JSON string or a dictionary.
		Password values are masked before display.

	.PARAMETER Response
		API response object. Token values are masked when the
		object is serialised to JSON for display.

	.PARAMETER ErrorRecord
		An error record from a failed API call. The HTTP status
		code and response body are extracted, masked, and
		displayed. Reads the body using ErrorDetails.Message
		first, falling back to the response stream.

	.EXAMPLE
		Write-ApiTrace -Headers $Headers -Body $JsonBody

	.EXAMPLE
		Write-ApiTrace -Response $Result

	.EXAMPLE
		Write-ApiTrace -ErrorRecord $_

	.OUTPUTS
		None. Writes to the information or host stream.

	.LINK
		Invoke-NasuniRestMethod
	#>
	[CmdletBinding()]
	param (
		$Headers,
		$Body,
		$Response,
		$ErrorRecord
	)

	if (-not $script:NasuniPoshApiTraceEnabled) { return }

	$MaskPassword = '********'
	$MaskToken    = '************************************'

	if ($Headers) {
		Write-HostMessage "Headers:" -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'

		$CleanHeaders = @{}
		foreach ($Key in $Headers.Keys) {
			if ($Key -eq 'Authorization') {
				$CleanHeaders[$Key] = $Headers[$Key] -replace `
					'(Token|Basic)\s+.+', "`$1 $MaskToken"
			} else {
				$CleanHeaders[$Key] = $Headers[$Key]
			}
		}

		Write-HostMessage ($CleanHeaders | ConvertTo-Json) -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
	}

	if ($Body) {
		Write-HostMessage "Body:" -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'

		if ($Body -is [string]) {
			$CleanBody = $Body
			if ($CleanBody -match '"password":\s*"(?<Password>.+)"') {
				$PasswordString = [regex]::Escape($Matches.Password)
				$CleanBody = $CleanBody -replace $PasswordString, $MaskPassword
			}
			if ($CleanBody -match '"token":\s*"(?<Token>.+)"') {
				$TokenString = [regex]::Escape($Matches.Token)
				$CleanBody = $CleanBody -replace $TokenString, $MaskToken
			}
			Write-HostMessage $CleanBody -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		} else {
			$BodyCopy = New-Object `
				"System.Collections.Generic.Dictionary[[String],[String]]"($Body)
			if ($BodyCopy.ContainsKey("password")) {
				$BodyCopy["password"] = $MaskPassword
			}
			if ($BodyCopy.ContainsKey("token")) {
				$BodyCopy["token"] = $MaskToken
			}
			Write-HostMessage ($BodyCopy | ConvertTo-Json) -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		}
	}

	if ($Response) {
		Write-HostMessage "Response:" -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'

		$ResponseJson = $Response | ConvertTo-Json
		$ResponseJson = $ResponseJson -replace `
			'("(?:token)":\s*")[^"]+(")', "`$1$MaskToken`$2"
		$ResponseJson = $ResponseJson -replace `
			'("(?:password)":\s*")[^"]+(")', "`$1$MaskPassword`$2"
		Write-HostMessage $ResponseJson -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
	}

	if ($ErrorRecord) {
		$StatusLabel = "unknown"
		try {
			if ($ErrorRecord.Exception.Response) {
				$Code = [int]$ErrorRecord.Exception.Response.StatusCode
				$StatusLabel = "$Code $($ErrorRecord.Exception.Response.StatusDescription)"
			}
		} catch {}

		Write-HostMessage "Error response ($StatusLabel):" `
			-ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'

		$ErrBody = $null
		if ($ErrorRecord.ErrorDetails -and
			$ErrorRecord.ErrorDetails.Message) {
			$ErrBody = $ErrorRecord.ErrorDetails.Message
		}
		if (-not $ErrBody -and
			$ErrorRecord.Exception.Response) {
			try {
				$ErrStream =
					$ErrorRecord.Exception.Response.GetResponseStream()
				if ($ErrStream) {
					if ($ErrStream.CanSeek) {
						$ErrStream.Position = 0
					}
					$ErrReader = New-Object `
						System.IO.StreamReader($ErrStream)
					$ErrBody = $ErrReader.ReadToEnd()
					$ErrReader.Close()
				}
			} catch {}

			if ($ErrBody -and -not $ErrorRecord.ErrorDetails) {
				try {
					$ErrorRecord.ErrorDetails =
						New-Object `
							System.Management.Automation.ErrorDetails(
								$ErrBody)
				} catch {}
			}
		}

		if ($ErrBody) {
			$ErrBody = $ErrBody -replace `
				'("(?:token)":\s*")[^"]+(")', "`$1$MaskToken`$2"
			$ErrBody = $ErrBody -replace `
				'("(?:password)":\s*")[^"]+(")', "`$1$MaskPassword`$2"
			Write-HostMessage $ErrBody `
				-ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		} else {
			Write-HostMessage "(no response body)" `
				-ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		}
	}
}
