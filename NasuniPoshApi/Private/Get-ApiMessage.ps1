function Resolve-FieldErrors {
	<#
	.SYNOPSIS
		Recursively extracts error messages from a nested NMC
		validation error object.

	.DESCRIPTION
		NMC validation errors can nest arbitrarily: each error
		object has a field name and either an error_messages
		array (leaf) or a nested errors array (branch). This
		function walks the tree and returns a single formatted
		string with the field path and all leaf messages.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 0, Mandatory = $true)]
		$FieldError,

		[Parameter(Position = 1)]
		[string]$ParentField = ""
	)

	$FieldName = $FieldError.field
	if ($FieldName -eq '__all__' -and $ParentField) {
		$DisplayField = $ParentField
	} elseif ($ParentField) {
		$DisplayField = "$ParentField.$FieldName"
	} else {
		$DisplayField = $FieldName
	}

	if ($FieldError.error_messages -and
		$FieldError.error_messages.Count -gt 0) {
		$Messages = $FieldError.error_messages -join "; "
		return "'$DisplayField' - $Messages"
	}

	if ($FieldError.errors -and
		$FieldError.errors.Count -gt 0) {
		$ChildResults = New-Object System.Collections.Generic.List[string]
		foreach ($Child in $FieldError.errors) {
			$ChildResult = Resolve-FieldErrors $Child $DisplayField
			if ($ChildResult) {
				$null = $ChildResults.Add($ChildResult)
			}
		}
		if ($ChildResults.Count -gt 0) {
			return $ChildResults -join "; "
		}
	}

	if ($DisplayField) {
		return "'$DisplayField'"
	}
}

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
		as-is.

	.PARAMETER Exception
		The error record or exception object from a failed API
		call. Typically the $_ variable inside a catch block.

	.EXAMPLE
		try { Invoke-RestMethod -Uri $Uri } catch { $ApiMessage = Get-ApiMessage $_ }

		Extracts the API message from a failed REST call.

	.OUTPUTS
		System.String
		A formatted error message, or the raw API response body
		if parsing fails, or nothing if no response body is
		available.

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
	if ($Exception.ErrorDetails -and
		$Exception.ErrorDetails.Message) {
		Write-Debug "${FnName}: Using ErrorDetails.Message"
		$RawBody = $Exception.ErrorDetails.Message
	}

	# Try ApiResponseBody NoteProperty attached by
	# Invoke-NasuniRestMethod when the original ErrorDetails
	# cannot survive a script-level throw.
	if (-not $RawBody) {
		$CheckEx = if ($Exception.Exception) {
			$Exception.Exception
		} else { $Exception }
		while ($CheckEx) {
			if ($CheckEx.PSObject.Properties['ApiResponseBody']) {
				Write-Debug (
					"${FnName}: Using ApiResponseBody " +
					"NoteProperty")
				$RawBody = $CheckEx.ApiResponseBody
				break
			}
			$CheckEx = $CheckEx.InnerException
		}
	}

	# Fall back to reading the response stream (Windows PS).
	# Walk the InnerException chain because re-thrown errors
	# may wrap the original WebException in a RuntimeException.
	if (-not $RawBody) {
		$CurrentEx = $Exception.Exception
		while ($CurrentEx) {
			if ($CurrentEx.Response) {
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
			$CurrentEx = $CurrentEx.InnerException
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
			"returning raw body."
		)
	}

	Write-Output $RawBody
}
