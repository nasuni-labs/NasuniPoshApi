function Clear-NmcNetworkInfoCache {
	<#
	.SYNOPSIS
		Clears the NMC network info cache, optionally targeting
		a single NMC hostname.

	.PARAMETER NmcHostname
		The NMC hostname whose cache to clear. When omitted,
		clears all hostnames.
	#>
	[CmdletBinding()]
	param (
		[string]$NmcHostname
	)

	if (-not $NmcHostname) {
		$script:NmcNetworkInfoCache = @{}
		Write-Debug (
			"NmcNetworkInfo cache cleared for all hostnames."
		)
		return
	}

	if ($null -eq $script:NmcNetworkInfoCache) {
		$script:NmcNetworkInfoCache = @{}
	}

	$CacheKey = $NmcHostname.ToLower()

	if ($script:NmcNetworkInfoCache.ContainsKey($CacheKey)) {
		$script:NmcNetworkInfoCache.Remove($CacheKey)
		Write-Debug (
			"NmcNetworkInfo cache cleared for '$NmcHostname'."
		)
	} else {
		Write-Debug (
			"NmcNetworkInfo cache: no entry for " +
			"'$NmcHostname' to clear."
		)
	}
}
