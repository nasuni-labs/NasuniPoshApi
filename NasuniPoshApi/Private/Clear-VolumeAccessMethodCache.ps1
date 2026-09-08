function Clear-VolumeAccessMethodCache {
	<#
	.SYNOPSIS
		Clears volume access method cache entries.

	.DESCRIPTION
		Removes cached access method decisions. Call with no
		parameters to clear all entries, with NmcHostname to
		clear all entries for that NMC, or with VolumeGuid and
		FilerSerialNumber to clear a specific entry.

	.PARAMETER NmcHostname
		Clear entries for this NMC hostname only.

	.PARAMETER VolumeGuid
		Combined with FilerSerialNumber, clears a single entry.

	.PARAMETER FilerSerialNumber
		Combined with VolumeGuid, clears a single entry.
	#>
	[CmdletBinding()]
	param (
		[string]$NmcHostname,
		[string]$VolumeGuid,
		[string]$FilerSerialNumber
	)

	if ($null -eq $script:VolumeAccessMethodCache) {
		$script:VolumeAccessMethodCache = @{}
	}

	if (-not $NmcHostname) {
		$script:VolumeAccessMethodCache = @{}
		Write-Debug "VolumeAccessMethod cache cleared (all hostnames)."
		return
	}

	$HostKey = $NmcHostname.ToLower()

	if (-not $script:VolumeAccessMethodCache.ContainsKey($HostKey)) {
		Write-Debug "No VolumeAccessMethod cache entry for '$NmcHostname'."
		return
	}

	if ($VolumeGuid -and $FilerSerialNumber) {
		$ItemKey = "$VolumeGuid|$FilerSerialNumber"
		if ($script:VolumeAccessMethodCache[$HostKey].ContainsKey($ItemKey)) {
			$script:VolumeAccessMethodCache[$HostKey].Remove($ItemKey)
			Write-Debug (
				"VolumeAccessMethod cache entry removed: " +
				"vol=$VolumeGuid, NEA=$FilerSerialNumber"
			)
		}
		return
	}

	$script:VolumeAccessMethodCache.Remove($HostKey)
	Write-Debug "VolumeAccessMethod cache cleared for '$NmcHostname'."
}
