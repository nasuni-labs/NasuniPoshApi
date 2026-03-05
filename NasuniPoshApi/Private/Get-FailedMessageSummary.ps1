function Get-FailedMessageSummary {
	<#
	.SYNOPSIS
		Fetches recent failed messages from the NMC for diagnostic context.

	.DESCRIPTION
		Best-effort diagnostic helper called by Wait-ApiResult when a
		write fails or times out. Queries the messages endpoint for
		recent failures on the same filer and returns a formatted summary
		string. Returns $null if no failures are found or if the fetch
		itself fails (never masks the original error).
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory)]
		[string]$NmcHostname,

		[Parameter(Mandatory)]
		[string]$UserName,

		[Parameter(Mandatory)]
		[string]$Password,

		[string]$FilerSerialNumber,

		[string]$ExcludeMessageId
	)

	try {
		$DiagUri = "https://$NmcHostname/api/" +
			"$($script:ModuleConstants.NmcApiVersion)/" +
			"messages/?limit=20&offset=0"

		$DiagGetParams = @{
			Hostname    = $NmcHostname
			UserName    = $UserName
			Password    = $Password
			Uri         = $DiagUri
			Method      = 'Get'
			ErrorAction = 'Stop'
		}
		$DiagResult = Invoke-NasuniRestMethod @DiagGetParams

		$Failed = @($DiagResult.items | Where-Object {
			$_.status -eq 'failure' -and
			$_.id -ne $ExcludeMessageId -and
			(-not $FilerSerialNumber -or
				$_.filer_serial_number -eq $FilerSerialNumber)
		})

		if ($Failed.Count -eq 0) { return $null }

		$Descriptions = $Failed | ForEach-Object {
			"'$($_.description)' ($($_.error.code): " +
			"$($_.error.description))"
		}
		$Summary = $Descriptions -join '; '

		$Scope = if ($FilerSerialNumber)
			{ "on this filer" } else { "on the NMC" }

		return (
			"$($Failed.Count) other failed message(s) " +
			"${Scope}: $Summary"
		)
	} catch {
		Write-Debug (
			"Get-FailedMessageSummary: diagnostic " +
			"fetch failed (non-fatal): " +
			"$($_.Exception.Message)"
		)
		return $null
	}
}
