function Confirm-ResourceAfterExpiry {
	<#
	.SYNOPSIS
		Verifies a resource exists after its message expired from the NMC.

	.DESCRIPTION
		Called by Wait-ApiResult when a message endpoint returns 404. The
		NMC API documents that synced messages have an expiration_time
		after which they are removed. Only synced messages expire; failure
		messages persist. A 404 therefore indicates the operation likely
		completed successfully.

		When a resource URL is available (caller-supplied or extracted from
		the message's applied_resource link), this function GETs the resource
		to positively confirm the operation succeeded. The raw resource data
		is returned in the result's .resource property.

		When a resource URL is available but the verification GET fails
		(transient 429, network issue, etc.), the function still treats the
		operation as synced based on the message-404 evidence, but returns a
		result without .resource data. A Write-Warning alerts the operator.
		Callers that need the resource (e.g. -PassThru) fall back to a
		direct GET of the resource.

		When no resource URL is available and PriorPending is true, the
		function returns a synthetic synced result based on the evidence
		that the message was previously observed as pending. When no URL
		is available and PriorPending is false, the original error is
		re-thrown since there is no evidence the operation succeeded.
	#>
	[CmdletBinding()]
	param (
		[string]$FnName,
		[string]$Action,
		[string]$NmcHostname,
		[string]$UserName,
		[string]$Password,
		[string]$ResourceUri,
		[string]$AppliedResourceUrl,
		[bool]$PriorPending,
		$OriginalError
	)

	$VerifyUrl = if ($ResourceUri) {
		$ResourceUri
	}
	elseif ($AppliedResourceUrl) {
		$AppliedResourceUrl
	}
	else {
		$null
	}

	if ($VerifyUrl) {
		$VerifyParams = @{
			Hostname    = $NmcHostname
			UserName    = $UserName
			Password    = $Password
			Uri         = $VerifyUrl
			Method      = 'Get'
			ErrorAction = 'Stop'
		}
		try {
			$VerifiedResource =
				Invoke-NasuniRestMethod @VerifyParams
			Write-Debug (
				"${FnName}: $Action message expired; " +
				"resource verified via GET."
			)
			Write-Verbose "$Action confirmed (synced)."
			return [PSCustomObject]@{
				status   = 'synced'
				resource = $VerifiedResource
			}
		} catch {
			Write-Debug (
				"${FnName}: $Action message expired " +
				"and resource verification failed: " +
				"$($_.Exception.Message)"
			)
			Write-Warning (
				"$Action completed but verification " +
				"failed: $($_.Exception.Message)"
			)
			return [PSCustomObject]@{
				status = 'synced'
			}
		}
	}

	if ($PriorPending) {
		Write-Debug (
			"${FnName}: $Action message expired (no " +
			"resource URL available for verification). " +
			"Treating as synced based on prior pending " +
			"status."
		)
		Write-Verbose "$Action confirmed (synced)."
		return [PSCustomObject]@{
			status = 'synced'
		}
	}

	Write-Debug (
		"${FnName}: $Action message returned 404 " +
		"with no prior pending status and no " +
		"resource URL for verification."
	)
	throw $OriginalError
}
