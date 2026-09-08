function Get-ApiMessage {
	<#
	.SYNOPSIS
		Extracts and formats the API error response body from an
		exception.

	.DESCRIPTION
		When a Nasuni API call fails, the HTTP response body often
		contains a detailed error message. This function extracts
		that response body and attempts to parse the Nasuni error
		JSON structure into a human-readable message.

		Nasuni error responses follow the ErrorResponse schema:
		  { "error": { "code": "...", "description": "...",
		    "errors": [{ "field": "...", "error_messages": ["..."] }] } }

		Handles both Windows PowerShell (5.1) and PowerShell
		Core (6+):
		- Tries ErrorDetails.Message first (both platforms)
		- Falls back to reading the response stream (Windows PS)

		If JSON parsing fails, the raw response body is returned
		as-is unless it looks like HTML. HTML bodies (NEA filer
		UI, generic HTTPS error pages) are omitted so they do
		not appear in user-facing errors.

	.PARAMETER Exception
		The error record or exception object from a failed API
		call. Typically the $_ variable inside a catch block.

	.EXAMPLE
		try { Invoke-RestMethod -Uri $Uri } catch { $ApiMessage = Get-ApiMessage $_ }

		Extracts the API message from a failed REST call.

	.OUTPUTS
		System.String
		A formatted error message, or the raw API response body
		if parsing fails and the body is not HTML, or nothing if
		no response body is available.

	.LINK
		Format-ErrorMessage
		Get-RootErrorMessage
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		$Exception
	)

	$FnName = $MyInvocation.MyCommand.Name
	$RawBody = $null

	# Try ErrorDetails.Message first (both PS Core and Desktop)
	$RawBody = Get-ErrorDetailsMessage $Exception
	if ($RawBody) {
		Write-Debug "${FnName}: Using ErrorDetails.Message"
	}

	# Try ApiResponseBody NoteProperty attached by
	# Invoke-NasuniRestMethod when the original ErrorDetails
	# cannot survive a script-level throw.
	if (-not $RawBody) {
		$CheckEx = $Exception
		if ($Exception.PSObject.Properties['Exception'] -and
			$Exception.Exception) {
			$CheckEx = $Exception.Exception
		}
		while ($CheckEx) {
			if ($CheckEx.PSObject.Properties['ApiResponseBody']) {
				Write-Debug (
					"${FnName}: Using ApiResponseBody " +
					"NoteProperty")
				$RawBody = $CheckEx.ApiResponseBody
				break
			}
			if ($CheckEx.PSObject.Properties['InnerException']) {
				$CheckEx = $CheckEx.InnerException
			} else {
				break
			}
		}
	}

	# Fall back to reading the response stream (Windows PS).
	# Walk the InnerException chain because re-thrown errors
	# may wrap the original WebException in a RuntimeException.
	if (-not $RawBody) {
		$CurrentEx = $Exception
		if ($Exception.PSObject.Properties['Exception'] -and
			$Exception.Exception) {
			$CurrentEx = $Exception.Exception
		}
		while ($CurrentEx) {
			if ($CurrentEx.PSObject.Properties['Response'] -and
				$CurrentEx.Response) {
				Write-Debug (
					"${FnName}: Found response on " +
					"$($CurrentEx.GetType().Name)"
				)
				try {
					$ResponseStream =
						$CurrentEx.Response.GetResponseStream()
					if ($ResponseStream) {
						if ($ResponseStream.CanSeek) {
							$ResponseStream.Position = 0
						}
						$StreamReader =
							New-Object System.IO.StreamReader(
								$ResponseStream)
						$RawBody = $StreamReader.ReadToEnd()
						$StreamReader.Close()
					}
				} catch {
					Write-Debug (
						"${FnName}: Stream read " +
						"failed: $($_.Exception.Message)"
					)
				}
				break
			}
			if ($CurrentEx.PSObject.Properties['InnerException']) {
				$CurrentEx = $CurrentEx.InnerException
			} else {
				break
			}
		}
	}

	if (-not $RawBody) {
		return
	}

	# Try to parse the Nasuni error JSON structure
	try {
		$Parsed = $RawBody | ConvertFrom-Json

		if ($Parsed.error) {
			$Description = $Parsed.error.description
			$FieldErrors = $Parsed.error.errors

			if ($FieldErrors -and $FieldErrors.Count -gt 0) {
				$Details = New-Object System.Collections.Generic.List[string]
				foreach ($FieldError in $FieldErrors) {
					$FieldMessages = Resolve-FieldErrors $FieldError
					if ($FieldMessages) {
						$null = $Details.Add($FieldMessages)
					}
				}
				$FormattedDetails = $Details -join "; "

				if ($Description) {
					Write-Output "$Description $FormattedDetails"
				} else {
					Write-Output $FormattedDetails
				}
				return
			}

			if ($Description) {
				Write-Output $Description
				return
			}
		}
	} catch {
		Write-Debug (
			"${FnName}: JSON parse failed, " +
			"returning raw body unless it is HTML."
		)
	}

	if (Test-HtmlResponseBody $RawBody) {
		# Intentional: log length only, not HTML body text.
		Write-Debug (
			"${FnName}: Omitting HTML response body " +
			"(length $($RawBody.Length))."
		)
		return
	}

	Write-Output $RawBody
}
