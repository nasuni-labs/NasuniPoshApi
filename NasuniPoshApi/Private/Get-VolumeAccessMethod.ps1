function Get-VolumeAccessMethod {
	<#
	.SYNOPSIS
		Determines the best method (DataAPI or CIFS) to access a
		volume's filesystem on a specific Edge Appliance.

	.DESCRIPTION
		Selects the highest-priority root share on the volume,
		determines whether DataAPI or CIFS should be used based on
		share properties, resolves a reachable network interface on
		the Edge Appliance, and caches the result.

		Share priority: mobile shares (DataAPI) are preferred over
		non-mobile shares with hide_unreadable=false and
		authall=true (CIFS), which are preferred over non-mobile
		shares with only hide_unreadable=false (CIFS).

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER UserName
		NMC API username.

	.PARAMETER Password
		NMC API password.

	.PARAMETER VolumeGuid
		GUID of the volume to access.

	.PARAMETER FilerSerialNumber
		Serial number of the target Edge Appliance.

	.PARAMETER MaxCacheAgeSeconds
		Maximum age of cached data in seconds before re-fetch.
		-1 (default) uses the module-level TTL. 0 forces a fresh
		fetch.

	.OUTPUTS
		PSCustomObject with ScanMode, ShareName, HostIP, and
		Available properties.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[string]$UserName,

		[Parameter(Mandatory = $true)]
		[string]$Password,

		[Parameter(Mandatory = $true)]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true)]
		[string]$FilerSerialNumber,

		[int]$MaxCacheAgeSeconds = -1
	)

	if ($null -eq $script:VolumeAccessMethodCache) {
		$script:VolumeAccessMethodCache = @{}
	}

	if ($MaxCacheAgeSeconds -lt 0) {
		if ($null -eq $script:LookupCacheTtlSeconds) {
			$script:LookupCacheTtlSeconds = 300
		}
		$MaxCacheAgeSeconds = $script:LookupCacheTtlSeconds
	}

	$HostKey = $NmcHostname.ToLower()
	$ItemKey = "$VolumeGuid|$FilerSerialNumber"
	$Now = [DateTime]::UtcNow

	if (-not $script:VolumeAccessMethodCache.ContainsKey($HostKey)) {
		$script:VolumeAccessMethodCache[$HostKey] = @{}
	}

	$CacheEntry = $script:VolumeAccessMethodCache[$HostKey][$ItemKey]

	if ($CacheEntry -and $MaxCacheAgeSeconds -gt 0) {
		$AgeSeconds = ($Now - $CacheEntry.AcquiredAt).TotalSeconds
		if ($AgeSeconds -lt $MaxCacheAgeSeconds) {
			Write-Debug (
				"VolumeAccessMethod cache hit " +
				"(vol: $VolumeGuid, NEA: $FilerSerialNumber, " +
				"age: $([math]::Round($AgeSeconds))s, " +
				"max: ${MaxCacheAgeSeconds}s)"
			)
			return $CacheEntry.Result
		}
		Write-Debug (
			"VolumeAccessMethod cache stale " +
			"(vol: $VolumeGuid, NEA: $FilerSerialNumber, " +
			"age: $([math]::Round($AgeSeconds))s > " +
			"max: ${MaxCacheAgeSeconds}s). Refreshing..."
		)
	} else {
		Write-Debug (
			"VolumeAccessMethod cache miss " +
			"(vol: $VolumeGuid, NEA: $FilerSerialNumber). Fetching..."
		)
	}

	$Unavailable = [PSCustomObject]@{
		ScanMode  = $null
		ShareName = $null
		HostIP    = $null
		Available = $false
	}

	# --- Fetch shares and select best root share ---

	$ShareParams = @{
		NmcHostname       = $NmcHostname
		UserName          = $UserName
		Password          = $Password
		FilerSerialNumber = $FilerSerialNumber
		VolumeGuid        = $VolumeGuid
		ErrorAction       = 'Stop'
	}

	try {
		$FilerShares = Get-NasuniShare @ShareParams
	} catch {
		Write-Debug "Failed to retrieve shares: $($_.Exception.Message)"
		return $Unavailable
	}

	$RootShares = @($FilerShares | Where-Object { $_.path -eq "\" })

	if (-not $RootShares) {
		Write-Debug "No root shares found on volume $VolumeGuid for NEA $FilerSerialNumber."
		return $Unavailable
	}

	$PrioritizedShares = New-Object System.Collections.Generic.List[PSCustomObject]
	$AuthAllShares = New-Object System.Collections.Generic.List[PSCustomObject]
	$OtherShares = New-Object System.Collections.Generic.List[PSCustomObject]

	foreach ($Share in $RootShares) {
		if ($Share.mobile -eq $true) {
			$null = $PrioritizedShares.Add($Share)
		} elseif ($Share.hide_unreadable -eq $false -and $Share.auth.authall -eq $true) {
			$null = $AuthAllShares.Add($Share)
		} elseif ($Share.hide_unreadable -eq $false) {
			$null = $OtherShares.Add($Share)
		}
	}
	$PrioritizedShares.AddRange($AuthAllShares)
	$PrioritizedShares.AddRange($OtherShares)

	if ($PrioritizedShares.Count -eq 0) {
		Write-Debug "No usable shares found (need mobile or hide_unreadable=false)."
		return $Unavailable
	}

	$ShareSelect = $PrioritizedShares[0]
	$ScanMode = if ($ShareSelect.mobile -eq $true) { "DataAPI" } else { "CIFS" }

	Write-Debug "Selected share '$($ShareSelect.name)' (mode: $ScanMode)"

	# --- Resolve a reachable network interface ---

	$FilerLookup = Get-FilerLookup `
		-NmcHostname $NmcHostname `
		-UserName $UserName `
		-Password $Password

	$NetworkInfoLookup = Get-NmcNetworkInfo `
		-NmcHostname $NmcHostname `
		-UserName $UserName `
		-Password $Password `
		-FilerLookup $FilerLookup

	$NetworkData = $NetworkInfoLookup[$FilerSerialNumber]

	if (-not $NetworkData -or -not $NetworkData.traffic_groups) {
		Write-Debug "No network interface info for NEA $FilerSerialNumber."
		return $Unavailable
	}

	$InterfaceList = @(
		$NetworkData.traffic_groups | ForEach-Object {
			[PSCustomObject]@{
				ipaddr        = $_.ipaddr
				mtu           = $_.mtu
				netmask       = $_.netmask
				mode          = $_.mode
				traffic_group = $_.traffic_group
				eths          = $_.eths
			}
		}
	)

	$SelectedIP = $null

	foreach ($Interface in $InterfaceList) {
		$HostIP = $Interface.ipaddr
		Write-Debug "Testing interface $HostIP for connectivity..."

		$TestParams = @{
			Hostname    = $HostIP
			NoNeaTest   = $true
			ErrorAction = 'Stop'
		}

		if ($UserName -and $Password) {
			$TestParams.UserName = $UserName
			$TestParams.Password = $Password
		} else {
			$TestParams.NoDataApiTest = $true
		}

		try {
			$TestResult = Test-NasuniEdgeAppliance @TestParams

			if ($ScanMode -eq "DataAPI") {
				$Passed = (
					$TestResult.DataApiTest -and
					$null -ne $TestResult.DataApiTest.Success -and
					$TestResult.DataApiTest.Success
				)
			} else {
				$Passed = (
					$TestResult.CifsTest -and
					$TestResult.CifsTest.Success
				)
			}

			if ($Passed) {
				$SelectedIP = $HostIP
				break
			}
		} catch {
			Write-Debug "Interface $HostIP test failed: $($_.Exception.Message)"
		}
	}

	if (-not $SelectedIP) {
		Write-Debug "No reachable interface found for $ScanMode on NEA $FilerSerialNumber."
		return $Unavailable
	}

	$Result = [PSCustomObject]@{
		ScanMode  = $ScanMode
		ShareName = $ShareSelect.name
		HostIP    = $SelectedIP
		Available = $true
	}

	$script:VolumeAccessMethodCache[$HostKey][$ItemKey] = @{
		Result     = $Result
		AcquiredAt = $Now
	}

	Write-Debug (
		"VolumeAccessMethod cached: vol=$VolumeGuid, " +
		"NEA=$FilerSerialNumber, mode=$ScanMode, " +
		"share=$($ShareSelect.name), ip=$SelectedIP"
	)

	return $Result
}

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
