function Get-NasuniFiler {
	<#
	.SYNOPSIS
		Retrieves Nasuni Edge Appliance (NEA) information from the
		Nasuni Management Console (NMC).

	.DESCRIPTION
		Queries the NMC API to gather Nasuni Edge Appliance
		information and outputs standard PowerShell objects to the
		pipeline. Unless -Raw is specified, enriches each NEA
		object with filer_description and network_info
		properties. The network_info data is fetched via
		Get-NmcNetworkInfo (cached NMC web scrape).

		Handles credential caching, API tokens, JSON formatting,
		throttling, and pagination automatically.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted. Supply
		this parameter to enable password caching for unattended
		automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and
		letting the password caching system handle credentials
		securely via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER FilerSerialNumber
		Optional. Serial number of a specific Edge Appliance. When
		omitted, returns all NEAs.

	.PARAMETER SelectFields
		A list of property names to include in the output.
		Defaults to "*" (all fields).

	.PARAMETER Raw
		When specified, skips all enrichment (filer_description,
		network_info) and returns objects as received from the
		API.

	.PARAMETER NoCache
		When specified, bypasses the network info cache and
		fetches fresh data from the NMC. Ignored when -Raw is
		also specified (no cache is used).

	.PARAMETER PageSize
		Number of items per API page. When omitted or 0, the
		API chooses its default page size. All pages are fetched
		automatically regardless of page size. Alias: -Limit.

	.PARAMETER First
		Return only the first N items from the API. Stops
		pagination early for efficiency. When specified without
		-PageSize, also sets the API page size to N.

	.PARAMETER Last
		Return only the last N items from the API. Calculates
		the correct offset to avoid fetching the full dataset.

	.EXAMPLE
		Get-NasuniFiler -NmcHostname nmc.example.com `
			-UserName admin

		Retrieves all NEAs from the specified NMC.

	.EXAMPLE
		Get-NasuniFiler -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80'

		Retrieves a specific NEA by serial number.

	.OUTPUTS
		PSObject
		Nasuni.Filer
		NEA objects with properties returned by the NMC API,
		plus filer_description and network_info (unless -Raw
		is specified).

	.NOTES
		Snake_case alias filer_serial_number matches the API
		property name for pipeline binding.

		The network_info enrichment requires the NMC account to
		have NMC Administrator access for the web login.

	.LINK
		Set-NasuniFiler

	.LINK
		Export-NasuniFiler
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		$SelectFields = "*",

		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last,

		[switch]$Raw,

		[switch]$NoCache
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	if ($First -and $Last) {
		$PSCmdlet.ThrowTerminatingError(
			(New-Object System.Management.Automation.ErrorRecord(
				(New-Object System.ArgumentException(
					'-First and -Last cannot be used together.')),
				'MutuallyExclusiveParameters',
				[System.Management.Automation.ErrorCategory]::InvalidArgument,
				$null)))
	}

	$EffectiveLimit = if ($PageSize -gt 0) { $PageSize }
		elseif ($First) { $First }
		else { 0 }
	$LimitQuery = if ($EffectiveLimit -gt 0) {
		"limit=$EffectiveLimit&"
	} else { '' }

	try {
		if (-not $Raw) {
			$NetInfoParams = @{
				NmcHostname = $NmcHostname
				UserName    = $UserName
				Password    = $Password
			}
			if ($NoCache) { $NetInfoParams['MaxCacheAgeSeconds'] = 0 }
			$NetworkInfoLookup = Get-NmcNetworkInfo @NetInfoParams
		}

		if ($FilerSerialNumber) {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/"
			Write-Verbose "Getting NEA '$FilerSerialNumber' from $NmcHostname..."
		} else {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"?${LimitQuery}offset=0"
			Write-Verbose "Getting NEA list from $NmcHostname..."
		}

		$RestParams = @{
			Hostname     = $NmcHostname
			UserName     = $UserName
			Password     = $Password
			Uri          = $GetUri
			Method       = 'Get'
			ErrorAction  = 'Stop'
		}
		if ($First) { $RestParams['MaxItems']  = $First }
		if ($Last)  { $RestParams['TailItems'] = $Last }
		$Result = Invoke-NasuniRestMethod @RestParams

		$Items = if ($FilerSerialNumber) { @($Result) } else { $Result.items }

		if (-not $Raw) {
			$HasNetworkInfo = $NetworkInfoLookup.Count -gt 0
		}

		foreach ($Object in $Items) {
			$Output = $Object
			$Output.PSObject.TypeNames.Insert(0, 'Nasuni.Filer')

			if (-not $Raw) {
				$Output | Add-Member -NotePropertyName filer_description `
					-NotePropertyValue $Object.description

				$NetworkData = $null
				$Serial = $Object.serial_number
				if ($HasNetworkInfo -and
					$NetworkInfoLookup.ContainsKey($Serial)) {
					$NetInfo = $NetworkInfoLookup[$Serial]
					$NetworkData = [PSCustomObject]@{
						serial_number = $Serial
						status        = $NetInfo.status
						errors        = $NetInfo.errors
						port1name     = $NetInfo.physical_ports.name
						port1duplex   = $NetInfo.physical_ports.duplex
						port1mtu      = $NetInfo.physical_ports.mtu
						port1mac      = $NetInfo.physical_ports.mac
						port1carrier  = $NetInfo.physical_ports.carrier
						port1speed    = $NetInfo.physical_ports.speed
						description   = $NetInfo.description
						nameservers   = $NetInfo.nameservers
						route         = $NetInfo.route
						hostname      = $NetInfo.hostname
						cloud_ip      = $NetInfo.cloud_ip
						ipaddr        = $NetInfo.traffic_groups.ipaddr
						mtu           = $NetInfo.traffic_groups.mtu
						netmask       = $NetInfo.traffic_groups.netmask
						mode          = $NetInfo.traffic_groups.mode
						traffic_group = $NetInfo.traffic_groups.traffic_group
						eths          = $NetInfo.traffic_groups.eths
						searchdomain  = $NetInfo.searchdomain
						guid          = $NetInfo.guid
						network_type  = $NetInfo.network_type
					}
				}

				$Output | Add-Member -NotePropertyName network_info `
					-NotePropertyValue $NetworkData

				if ($HasNetworkInfo -and -not $NetworkData) {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Get network info" `
						-Context @{
							filer = $Object.description
							nmc   = $NmcHostname
						}
					Write-Error $ErrorMsg
				}
			}

			$Output | Select-Object $SelectFields | Write-Output
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get NEA" `
			-Context @{
				nmc   = $NmcHostname
				filer = $FilerSerialNumber
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
