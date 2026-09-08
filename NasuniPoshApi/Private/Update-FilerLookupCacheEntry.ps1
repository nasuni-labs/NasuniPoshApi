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
