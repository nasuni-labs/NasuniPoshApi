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
		- Password, passphrase, key file, and CA certificate
		  values in JSON string bodies
		- Password, passphrase, key file, and CA certificate
		  values in multipart form bodies
		- Password, passphrase, key file, and CA certificate
		  values in dictionary bodies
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
	# An escaped quote stays inside the value. A blank value
	# stays blank. A missing closing quote masks through the
	# end of the text.
	$JsonSecretPattern = (
		'("(?:password|passphrase|key_file|ca_cert)"\s*:\s*")' +
		'(?:\\.|[^"])+("|$)'
	)
	$JsonTokenPattern = (
		'("(?:token)"\s*:\s*")(?:\\.|[^"])+("|$)'
	)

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
			# The first line is the boundary. It may contain
			# hyphens and other punctuation.
			if ($CleanBody -match '(?m)^--([^\r\n]+)') {
				$Boundary = $Matches[1]
				$Delimiter = '--' + $Boundary
				$Pieces = [regex]::Split(
					$CleanBody, [regex]::Escape($Delimiter))
				for ($Index = 0; $Index -lt $Pieces.Count; $Index++) {
					$Piece = $Pieces[$Index]
					$NameMatch = [regex]::Match(
						$Piece,
						'name="(password|passphrase|key_file|ca_cert)"')
					if (-not $NameMatch.Success) { continue }
					$Sep = "`r`n`r`n"
					$Blank = $Piece.IndexOf($Sep)
					if ($Blank -lt 0) {
						$Sep = "`n`n"
						$Blank = $Piece.IndexOf($Sep)
					}
					if ($Blank -lt 0) {
						$Pieces[$Index] = $MaskPassword
						continue
					}
					$Head = $Piece.Substring(0, $Blank + $Sep.Length)
					$Tail = $Piece.Substring($Blank + $Sep.Length)
					$Suffix = ''
					if ($Tail.EndsWith("`r`n")) {
						$Suffix = "`r`n"
					} elseif ($Tail.EndsWith("`n")) {
						$Suffix = "`n"
					}
					$Pieces[$Index] = $Head + $MaskPassword + $Suffix
				}
				$CleanBody = [string]::Join($Delimiter, $Pieces)
			}
			$CleanBody = $CleanBody -replace `
				$JsonSecretPattern, "`$1$MaskPassword`$2"
			$CleanBody = $CleanBody -replace `
				$JsonTokenPattern, "`$1$MaskToken`$2"
			Write-HostMessage $CleanBody -ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		} else {
			$BodyCopy = New-Object `
				"System.Collections.Generic.Dictionary[[String],[String]]"($Body)
			foreach ($SecretKey in @(
				'password', 'passphrase', 'key_file', 'ca_cert')) {
				if ($BodyCopy.ContainsKey($SecretKey)) {
					$BodyCopy[$SecretKey] = $MaskPassword
				}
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
			$JsonTokenPattern, "`$1$MaskToken`$2"
		$ResponseJson = $ResponseJson -replace `
			$JsonSecretPattern, "`$1$MaskPassword`$2"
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

		$ErrBody = Get-ErrorDetailsMessage $ErrorRecord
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

			if ($ErrBody -and -not (Get-ErrorDetailsMessage $ErrorRecord)) {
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
				$JsonTokenPattern, "`$1$MaskToken`$2"
			$ErrBody = $ErrBody -replace `
				$JsonSecretPattern, "`$1$MaskPassword`$2"
			Write-HostMessage $ErrBody `
				-ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		} else {
			Write-HostMessage "(no response body)" `
				-ForegroundColor DarkCyan -Tags 'NasuniPoshApiTrace'
		}
	}
}
