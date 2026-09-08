function Get-FilerLookup {
	<#
	.SYNOPSIS
		Returns a hashtable of Nasuni Edge Appliance (NEA) serial
		numbers to NEA objects, backed by a time-aware
		script-scoped cache.

	.DESCRIPTION
		Fetches all NEAs from the NMC API in a single call and
		returns a hashtable keyed by serial_number. The result is
		cached per NMC hostname with a configurable staleness
		threshold. Subsequent calls within the staleness window
		return the cached hashtable without an API call.

		Use this instead of per-object NEA lookups whenever a
		function needs to enrich output with NEA descriptions.
		The companion function Clear-FilerLookupCache can be used
		to force a refresh after changes (e.g., Set-NasuniFiler).

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER UserName
		NMC API username.

	.PARAMETER Password
		NMC API password.

	.PARAMETER MaxCacheAgeSeconds
		Maximum age of the cached data in seconds before it is
		considered stale and re-fetched. When -1 (the default),
		uses the module-level setting from
		$script:LookupCacheTtlSeconds (initially 300s /
		5 minutes). Set to 0 to force a fresh fetch. The
		module-level default can be changed via
		Set-NasuniPoshApiCacheExpiration.

	.PARAMETER Limit
		Number of items per API page. Defaults to 500 to capture
		all NEAs in a single page for most environments.

	.OUTPUTS
		System.Collections.Hashtable
		Keys are NEA serial numbers; values are full NEA API
		objects (with description, serial_number, management_state,
		settings, etc.). An additional _CacheAcquiredAt key
		contains the UTC timestamp of when the data was fetched.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[string]$UserName,

		[Parameter(Mandatory = $true)]
		[string]$Password,

		[int]$MaxCacheAgeSeconds = -1,

		[int]$Limit = 500
	)

	if ($null -eq $script:FilerLookupCache) {
		$script:FilerLookupCache = @{}
	}

	if ($MaxCacheAgeSeconds -lt 0) {
		if ($null -eq $script:LookupCacheTtlSeconds) {
			$script:LookupCacheTtlSeconds = 300
		}
		$MaxCacheAgeSeconds = $script:LookupCacheTtlSeconds
	}

	$CacheKey = $NmcHostname.ToLower()
	$Now = [DateTime]::UtcNow
	$CacheEntry = $script:FilerLookupCache[$CacheKey]

	if ($CacheEntry -and $MaxCacheAgeSeconds -gt 0) {
		$AgeSeconds = ($Now - $CacheEntry.AcquiredAt).TotalSeconds
		if ($AgeSeconds -lt $MaxCacheAgeSeconds) {
			Write-Debug (
				"FilerLookup cache hit for '$NmcHostname' " +
				"(age: $([math]::Round($AgeSeconds))s, " +
				"count: $($CacheEntry.Count), " +
				"max: ${MaxCacheAgeSeconds}s)"
			)
			return $CacheEntry.Lookup
		}
		Write-Debug (
			"FilerLookup cache stale for '$NmcHostname' " +
			"(age: $([math]::Round($AgeSeconds))s > " +
			"max: ${MaxCacheAgeSeconds}s). Refreshing..."
		)
	} else {
		Write-Debug "FilerLookup cache miss for '$NmcHostname'. Fetching..."
	}

	$GetUri = "https://$NmcHostname/api/" +
		"$($script:ModuleConstants.NmcApiVersion)/filers/" +
		"?limit=$Limit&offset=0"

	$RestParams = @{
		Hostname    = $NmcHostname
		UserName    = $UserName
		Password    = $Password
		Uri         = $GetUri
		Method      = 'Get'
		ErrorAction = 'Stop'
	}
	$Response = Invoke-NasuniRestMethod @RestParams

	$Lookup = @{}
	foreach ($Filer in $Response.items) {
		$Lookup[$Filer.serial_number] = $Filer
	}

	$Lookup['_CacheAcquiredAt'] = $Now

	$script:FilerLookupCache[$CacheKey] = @{
		Lookup     = $Lookup
		AcquiredAt = $Now
		Count      = $Response.items.Count
	}

	Write-Debug (
		"FilerLookup cache populated for '$NmcHostname': " +
		"$($Response.items.Count) NEAs cached at $($Now.ToString('o'))"
	)

	return $Lookup
}
