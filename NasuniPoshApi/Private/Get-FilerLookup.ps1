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

function Clear-FilerLookupCache {
	<#
	.SYNOPSIS
		Clears Nasuni Edge Appliance (NEA) lookup cache entries,
		optionally targeting a single NEA by serial number or
		description.

	.DESCRIPTION
		Removes cached NEA data at varying levels of precision.
		Called automatically by Set-NasuniFiler after a successful
		update to ensure subsequent lookups see fresh data.

		When only NmcHostname is supplied, the entire hostname
		cache is cleared (all NEAs for that NMC). When
		FilerSerialNumber or Description is also supplied, only
		the matching entry is removed - the rest of the cache
		remains valid.

	.PARAMETER NmcHostname
		The NMC hostname whose cache to operate on.
		When omitted (and no other params), clears all hostnames.

	.PARAMETER FilerSerialNumber
		Optional. Removes only the cache entry for this serial
		number. Requires NmcHostname.

	.PARAMETER Description
		Optional. Finds and removes the cache entry whose
		description matches this value. Requires NmcHostname.
		If both FilerSerialNumber and Description are supplied,
		FilerSerialNumber takes precedence.
	#>
	[CmdletBinding()]
	param (
		[string]$NmcHostname,

		[string]$FilerSerialNumber,

		[string]$Description
	)

	if (-not $NmcHostname) {
		$script:FilerLookupCache = @{}
		Write-Debug "FilerLookup cache cleared for all hostnames."
		return
	}

	if ($null -eq $script:FilerLookupCache) {
		$script:FilerLookupCache = @{}
	}

	$CacheKey = $NmcHostname.ToLower()
	$CacheEntry = $script:FilerLookupCache[$CacheKey]

	if (-not $CacheEntry) {
		Write-Debug (
			"FilerLookup cache: no entry for '$NmcHostname' " +
			"to clear."
		)
		return
	}

	if ($FilerSerialNumber) {
		if ($CacheEntry.Lookup.ContainsKey($FilerSerialNumber)) {
			$CacheEntry.Lookup.Remove($FilerSerialNumber)
			$CacheEntry.Count = [math]::Max(
				0, $CacheEntry.Count - 1)
			Write-Debug (
				"FilerLookup cache: removed NEA " +
				"'$FilerSerialNumber' from '$NmcHostname'."
			)
		} else {
			Write-Debug (
				"FilerLookup cache: NEA " +
				"'$FilerSerialNumber' not found in " +
				"'$NmcHostname' cache."
			)
		}
		return
	}

	if ($Description) {
		$MatchKey = $null
		foreach ($Key in $CacheEntry.Lookup.Keys) {
			if ($Key -eq '_CacheAcquiredAt') { continue }
			$Entry = $CacheEntry.Lookup[$Key]
			if ($Entry.description -eq $Description) {
				$MatchKey = $Key
				break
			}
		}

		if ($MatchKey) {
			$CacheEntry.Lookup.Remove($MatchKey)
			$CacheEntry.Count = [math]::Max(
				0, $CacheEntry.Count - 1)
			Write-Debug (
				"FilerLookup cache: removed NEA with " +
				"description '$Description' (serial: " +
				"$MatchKey) from '$NmcHostname'."
			)
		} else {
			Write-Debug (
				"FilerLookup cache: no NEA with " +
				"description '$Description' found in " +
				"'$NmcHostname' cache."
			)
		}
		return
	}

	$script:FilerLookupCache.Remove($CacheKey)
	Write-Debug "FilerLookup cache cleared for '$NmcHostname'."
}

function Update-FilerLookupCacheEntry {
	<#
	.SYNOPSIS
		Updates a single Nasuni Edge Appliance (NEA) entry in the
		lookup cache without invalidating other entries.

	.DESCRIPTION
		Replaces the cached object for a specific NEA serial
		number with a fresh object. This is the preferred
		invalidation path when the caller already has the updated
		NEA data (e.g., after a PassThru fetch), as it avoids
		a full cache re-fetch on the next Get-FilerLookup call.

		If no cache exists for the specified hostname, this is a
		no-op - the next Get-FilerLookup call will populate the
		cache fresh.

	.PARAMETER NmcHostname
		The NMC hostname whose cache to update.

	.PARAMETER FilerSerialNumber
		The serial number of the NEA entry to update.

	.PARAMETER FilerObject
		The fresh NEA API object to store in the cache.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true)]
		$FilerObject
	)

	if ($null -eq $script:FilerLookupCache) {
		$script:FilerLookupCache = @{}
	}

	$CacheKey = $NmcHostname.ToLower()
	$CacheEntry = $script:FilerLookupCache[$CacheKey]

	if (-not $CacheEntry) {
		Write-Debug (
			"FilerLookup cache: no entry for '$NmcHostname'. " +
			"Skipping in-place update for '$FilerSerialNumber'."
		)
		return
	}

	$IsNew = -not $CacheEntry.Lookup.ContainsKey(
		$FilerSerialNumber)
	$CacheEntry.Lookup[$FilerSerialNumber] = $FilerObject

	if ($IsNew) {
		$CacheEntry.Count++
	}

	Write-Debug (
		"FilerLookup cache: updated NEA " +
		"'$FilerSerialNumber' in '$NmcHostname' " +
		"($(if ($IsNew) { 'added' } else { 'replaced' }))."
	)
}
