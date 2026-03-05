function Clear-NasuniPoshApiTokenCache {
	<#
	.SYNOPSIS
		Clears cached API authentication tokens, optionally
		targeting a specific hostname, token type, or both.

	.DESCRIPTION
		Removes cached NMC API and Data API tokens from the
		in-memory token list. Supports surgical invalidation:
		clear all tokens, clear by hostname, clear by type, or
		clear a specific hostname+type combination. The next API
		call for a cleared entry will require re-authentication.

	.PARAMETER Hostname
		The hostname whose cached tokens to remove. When
		omitted (and no Type), clears all cached tokens.

	.PARAMETER Type
		Token type to clear: 'NMC' or 'DataAPI'. When combined
		with Hostname, removes only the matching entry. When
		used alone, removes all tokens of that type regardless
		of hostname.

	.EXAMPLE
		Clear-NasuniPoshApiTokenCache

		Clears all cached tokens.

	.EXAMPLE
		Clear-NasuniPoshApiTokenCache -Hostname "nmc.example.com"

		Clears all cached tokens (NMC and DataAPI) for the
		specified hostname.

	.EXAMPLE
		Clear-NasuniPoshApiTokenCache -Type NMC

		Clears all cached NMC tokens regardless of hostname.

	.EXAMPLE
		Clear-NasuniPoshApiTokenCache -Hostname "nmc.example.com" `
			-Type NMC

		Clears only the NMC token for the specified hostname.

	.OUTPUTS
		None.

	.LINK
		Get-NasuniApiToken
	#>
	[CmdletBinding()]
	param (
		[string]$Hostname,

		[ValidateSet("NMC", "DataAPI")]
		[string]$Type
	)

	$Fn = $MyInvocation.MyCommand.Name

	if (-not (Test-Path variable:script:ApiTokenList) -or
		$null -eq $script:ApiTokenList) {
		$script:ApiTokenList = New-Object `
			System.Collections.Generic.List[PSCustomObject]
		Write-Verbose (
			"$Fn : API token cache was not initialized. " +
			"Initialized empty cache."
		)
		return
	}

	if (-not $Hostname -and -not $Type) {
		$RemovedCount = $script:ApiTokenList.Count
		$script:ApiTokenList = New-Object `
			System.Collections.Generic.List[PSCustomObject]
		Write-Verbose (
			"$Fn : Cleared all " +
			"$RemovedCount cached API token(s)."
		)
		return
	}

	$FilterParts = @()
	if ($Hostname) { $FilterParts += "Hostname='$Hostname'" }
	if ($Type)     { $FilterParts += "Type='$Type'" }
	$FilterText = $FilterParts -join ', '

	$ToRemove = @($script:ApiTokenList | Where-Object {
		$HostMatch = -not $Hostname -or
			$_.Hostname -eq $Hostname
		$TypeMatch = -not $Type -or
			$_.Type -eq $Type
		$HostMatch -and $TypeMatch
	})

	if ($ToRemove.Count -eq 0) {
		Write-Verbose (
			"$Fn : No cached tokens match " +
			"filter ($FilterText) - nothing to remove."
		)
		return
	}

	foreach ($Entry in $ToRemove) {
		$null = $script:ApiTokenList.Remove($Entry)
		Write-Verbose (
			"$Fn : Removed cached API token " +
			"(Hostname='$($Entry.Hostname)', " +
			"Type='$($Entry.Type)', " +
			"Expires=$($Entry.ExpireDateTime))."
		)
	}

	$Remaining = $script:ApiTokenList.Count
	Write-Verbose (
		"$Fn : Removed $($ToRemove.Count) token(s) " +
		"matching ($FilterText). " +
		"$Remaining token(s) remaining in cache."
	)
}
