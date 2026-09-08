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
