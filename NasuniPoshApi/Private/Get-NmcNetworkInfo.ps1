function Get-NmcNetworkInfo {
	<#
	.SYNOPSIS
		Returns a cached hashtable of NEA network information
		scraped from the NMC web interface.

	.DESCRIPTION
		Logs into the NMC web UI (CSRF + form POST) and fetches
		/filers/network/json/ to retrieve per-NEA network details
		including traffic groups, physical ports, and DNS settings.

		Results are cached per NMC hostname with a configurable
		staleness threshold. The NMC account must have NMC
		Administrator access for the web login to succeed.

		When FilerLookup is provided, any filer serial present in
		the lookup but missing from the network scrape result gets
		a synthetic entry with traffic_groups containing the
		filer's description (DNS hostname) as ipaddr. This
		ensures callers always receive usable interface data
		without needing their own fallback logic.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER UserName
		NMC API / web UI username.

	.PARAMETER Password
		NMC API / web UI password.

	.PARAMETER FilerLookup
		Optional. A hashtable from Get-FilerLookup keyed by serial
		number. When provided, filers present in this lookup but
		missing from the scrape result receive a synthetic entry
		with traffic_groups containing the filer description as
		ipaddr, so callers always get usable interface data.

	.PARAMETER MaxCacheAgeSeconds
		Maximum age of the cached data in seconds before it is
		considered stale and re-fetched. When -1 (the default),
		uses the module-level setting from
		$script:LookupCacheTtlSeconds (initially 300s /
		5 minutes). Set to 0 to force a fresh fetch. The
		module-level default can be changed via
		Set-NasuniPoshApiCacheExpiration.

	.OUTPUTS
		System.Collections.Hashtable
		Keys are NEA serial numbers; values are the raw NMC web
		response objects for each filer (with traffic_groups,
		description, hostname, cloud_ip, physical_ports, etc.).
		Filers missing from the scrape but present in FilerLookup
		receive a synthetic entry. An additional _CacheAcquiredAt
		key contains the UTC timestamp of when the data was
		fetched.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[string]$UserName,

		[Parameter(Mandatory = $true)]
		[string]$Password,

		[hashtable]$FilerLookup,

		[int]$MaxCacheAgeSeconds = -1
	)

	$FnName = $MyInvocation.MyCommand.Name

	if ($null -eq $script:NmcNetworkInfoCache) {
		$script:NmcNetworkInfoCache = @{}
	}

	if ($MaxCacheAgeSeconds -lt 0) {
		if ($null -eq $script:LookupCacheTtlSeconds) {
			$script:LookupCacheTtlSeconds = 300
		}
		$MaxCacheAgeSeconds = $script:LookupCacheTtlSeconds
	}

	$CacheKey = $NmcHostname.ToLower()
	$Now = [DateTime]::UtcNow
	$CacheEntry = $script:NmcNetworkInfoCache[$CacheKey]
	$Lookup = $null

	#region Cache check

	if ($CacheEntry -and $MaxCacheAgeSeconds -gt 0) {
		$AgeSeconds = ($Now - $CacheEntry.AcquiredAt).TotalSeconds
		if ($AgeSeconds -lt $MaxCacheAgeSeconds) {
			Write-Debug (
				"${FnName}: cache hit for '$NmcHostname' " +
				"(age: $([math]::Round($AgeSeconds))s, " +
				"count: $($CacheEntry.Count), " +
				"max: ${MaxCacheAgeSeconds}s)"
			)
			$Lookup = $CacheEntry.Lookup
		} else {
			Write-Debug (
				"${FnName}: cache stale for " +
				"'$NmcHostname' " +
				"(age: $([math]::Round($AgeSeconds))s " +
				"> max: ${MaxCacheAgeSeconds}s). " +
				"Refreshing..."
			)
		}
	} else {
		Write-Debug (
			"${FnName}: cache miss for '$NmcHostname'. " +
			"Fetching..."
		)
	}

	#endregion

	#region Scrape (on cache miss)

	if ($null -eq $Lookup) {
		$Lookup = @{}

		try {
			Write-Verbose (
				"${FnName}: Scraping network info from " +
				"'$NmcHostname'..."
			)

			$LoginUri = "https://$NmcHostname/login/?next=/"
			$WebRequestParams = @{
				uri             = $LoginUri
				SessionVariable = 'WebSession'
				UseBasicParsing = $true
				Verbose         = $false
			}

			if ($PSVersionTable.PSVersion.Major -ge 6) {
				$WebRequestParams['SkipCertificateCheck'] = $true
			}

			$GetLogin = Invoke-WebRequest @WebRequestParams
			$CsrfToken = $GetLogin.InputFields[0].value

			Write-Debug "${FnName}: CSRF middleware token retrieved."

			$LoginFormInput = [ordered]@{
				"csrfmiddlewaretoken" = $CsrfToken
				"username"            = $UserName
				"password"            = $Password
			}

			$WebRestParams = @{
				Uri        = $LoginUri
				WebSession = $WebSession
				Method     = 'POST'
				Headers    = @{ "Referer" = $LoginUri }
				Body       = $LoginFormInput
			}

			if ($PSVersionTable.PSVersion.Major -ge 6) {
				$WebRestParams['SkipCertificateCheck'] = $true
			}

			if (-not $script:ModuleDebugMode) {
				$WebRestParams['Verbose'] = $false
			}

			$SubmitLogin = Invoke-RestMethod @WebRestParams

			if ($SubmitLogin.success -eq "True") {
				Write-Debug "${FnName}: NMC web login success."

				$NetworkUri =
					"https://$NmcHostname/filers/network/json/"
				$WebRestParams = @{
					Uri        = $NetworkUri
					Method     = 'Get'
					WebSession = $WebSession
				}

				if ($PSVersionTable.PSVersion.Major -ge 6) {
					$WebRestParams['SkipCertificateCheck'] = $true
				}

				if ($DebugPreference -eq 'SilentlyContinue') {
					$WebRestParams['Verbose'] = $false
				}

				$GetNetwork = Invoke-RestMethod @WebRestParams

				$SerialList = ($GetNetwork |
					Get-Member -MemberType NoteProperty).Name

				$SerialCount =
					($SerialList | Measure-Object).Count

				if ($SerialCount -gt 0) {
					Write-Verbose (
						"${FnName}: Got network info for " +
						"$SerialCount NEAs."
					)

					foreach ($Serial in $SerialList) {
						$Lookup[$Serial] =
							$GetNetwork."$Serial"
					}

					$Lookup['_CacheAcquiredAt'] = $Now
				} else {
					Write-Debug (
						"${FnName}: No NEA network data " +
						"returned. Verify '$UserName' has " +
						"NMC Administrator access."
					)
				}
			} else {
				Write-Debug (
					"${FnName}: NMC web login failed. " +
					"Verify '$UserName' has NMC " +
					"Administrator access."
				)
			}
		} catch {
			Write-Debug (
				"${FnName}: Network info scrape " +
				"failed: $($_.Exception.Message)"
			)
		}

		$script:NmcNetworkInfoCache[$CacheKey] = @{
			Lookup     = $Lookup
			AcquiredAt = $Now
			Count      = $Lookup.Count
		}

		Write-Debug (
			"${FnName}: cache populated for " +
			"'$NmcHostname': $($Lookup.Count) entries " +
			"cached at $($Now.ToString('o'))"
		)
	}

	#endregion

	#region Fallback for missing filers

	if ($FilerLookup) {
		foreach ($Serial in $FilerLookup.Keys) {
			if ($Serial -eq '_CacheAcquiredAt') {
				continue
			}
			if ($Lookup.ContainsKey($Serial)) {
				continue
			}

			$Filer = $FilerLookup[$Serial]
			if (-not $Filer -or -not $Filer.description) {
				continue
			}

			$Description = $Filer.description

			Write-Debug (
				"${FnName}: No network data for NEA " +
				"'$Description' ($Serial); attempting " +
				"DNS resolution of description."
			)

			try {
				$DnsResult =
					[System.Net.Dns]::GetHostAddresses(
						$Description
					)

				$Ipv4 = $DnsResult |
					Where-Object {
						$_.AddressFamily -eq
						[System.Net.Sockets.AddressFamily]::InterNetwork
					} |
					Select-Object -First 1

				if ($Ipv4) {
					$ResolvedIp = $Ipv4.IPAddressToString

					Write-Debug (
						"${FnName}: DNS resolved " +
						"'$Description' -> $ResolvedIp " +
						"for NEA $Serial."
					)

					$Lookup[$Serial] = [PSCustomObject]@{
						traffic_groups = @(
							[PSCustomObject]@{
								ipaddr = $ResolvedIp
							}
						)
						description    = $Description
						_fallback      = $true
					}
				} else {
					Write-Debug (
						"${FnName}: DNS resolved " +
						"'$Description' but no IPv4 " +
						"addresses returned " +
						"(serial: $Serial)."
					)
					$ErrorMsg = Format-ErrorMessage `
						-Action "Get network info" `
						-Context @{
							filer  = $Description
							reason = "DNS resolved but returned no IPv4 address"
						}
					Write-Error $ErrorMsg
				}
			} catch {
				Write-Debug (
					"${FnName}: DNS resolution failed " +
					"for '$Description' " +
					"(serial: $Serial): " +
					"$($_.Exception.Message)"
				)
				$ErrorMsg = Format-ErrorMessage `
					-Action "Get network info" `
					-Context @{
						filer  = $Description
						reason = "DNS resolution failed"
					} `
					-Exception $_
				Write-Error $ErrorMsg
			}
		}
	}

	#endregion

	return $Lookup
}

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
