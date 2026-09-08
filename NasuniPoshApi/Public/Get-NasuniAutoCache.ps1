function Get-NasuniAutoCache {
	<#
	.SYNOPSIS
		Retrieves auto-cache folder configuration from the Nasuni Management Console.

	.DESCRIPTION
		Queries the NMC API for auto-cached folder entries on one or more volumes
		and Nasuni Edge Appliances (NEAs). Auto-caching ensures that specific
		folders are proactively pulled into the local cache on an Edge Appliance.
		Results can be filtered by volume, NEA, or both. Each output object is
		enriched with a filer_description property (unless -Raw is specified)
		and tagged with PSTypeName Nasuni.AutoCache.

	.PARAMETER UserName
		NMC API username. If omitted, you will be prompted interactively. Supply
		this parameter to enable password caching and unattended automation.

	.PARAMETER Password
		NMC API password. If omitted and UserName is specified, the cached
		credential is used. Avoid passing plain-text passwords in scripts; rely
		on the DPAPI-backed password cache instead.

	.PARAMETER NmcHostname
		The Nasuni Management Console hostname or IP address. Required for every
		API call.

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume. Find this via
		Get-NasuniVolume, or in the NMC File Browser URL. Not visible
		in the NMC UI. If omitted, all volumes are queried.

	.PARAMETER FilerSerialNumber
		The serial number of the target Nasuni Edge Appliance. Find this via
		Get-NasuniFiler, or in the NMC UI under Filers. If omitted, all
		NEAs are queried. Requires VolumeGuid when specified.

	.PARAMETER Raw
		When specified, skips all enrichment (filer_description)
		and returns objects as received from the API.

	.PARAMETER NoCache
		When specified, bypasses the filer lookup cache and
		fetches fresh NEA data from the API. Ignored when -Raw
		is also specified (no cache is used).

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
		Get-NasuniAutoCache -NmcHostname nmc.example.com -UserName admin

		Returns all auto-cached folders across all volumes and NEAs.

	.EXAMPLE
		Get-NasuniAutoCache -Verbose -NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80'

		Returns auto-cached folders for the specified volume and NEA with
		verbose output.

	.OUTPUTS
		Nasuni.AutoCache
		Each object represents an auto-cached folder entry from
		the NMC API, plus filer_description (unless -Raw is
		specified).

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number match API property names for pipeline binding.

	.LINK
		Get-NasuniVolume

	.LINK
		Get-NasuniFiler

	.LINK
		Invoke-NasuniRestMethod

	.LINK
		Set-NasuniAutoCache

	.LINK
		Export-NasuniAutoCache
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Position = 4, ValueFromPipelineByPropertyName = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Position = 5, ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Position = 6, ValueFromPipelineByPropertyName = $true)]
		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last,

		[switch]$Raw,

		[switch]$NoCache
	)

	begin {
		if (-not $UserName) {
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString -UserName $UserName
		}
	}

	process {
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
			if ($FilerSerialNumber -and -not $VolumeGuid) {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Get auto-cache" `
					-Context @{ reason = "FilerSerialNumber requires VolumeGuid" }
				Write-Error $ErrorMsg
				return
			}

			if ($VolumeGuid) {
				$VolumeGuidParameter = "$VolumeGuid/"
			}

			if ($FilerSerialNumber) {
				$FilerSerialNumberParameter = "$FilerSerialNumber/"
			}

			$GetUri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$($VolumeGuidParameter)filers/" +
				"$($FilerSerialNumberParameter)auto-cached-folders/" +
				"?${LimitQuery}offset=0"

			Write-Verbose "Getting auto-cache info: NEA '$FilerSerialNumber', volume '$VolumeGuid'..."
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
			$Response = Invoke-NasuniRestMethod @RestParams

			if (-not $Response.items) {
				Write-Verbose "Query returned no auto-cached items matching query."
			}

			if (-not $Raw) {
				$LookupParams = @{
					NmcHostname = $NmcHostname
					UserName    = $UserName
					Password    = $Password
				}
				if ($NoCache) { $LookupParams['MaxCacheAgeSeconds'] = 0 }
				$FilerLookup = Get-FilerLookup @LookupParams
			}

			foreach ($Item in $Response.items) {
				$Item.PSObject.TypeNames.Insert(0, 'Nasuni.AutoCache')

				if (-not $Raw) {
					$FilerInfo = $FilerLookup[$Item.filer_serial_number]
					$Item | Add-Member -NotePropertyName filer_description `
						-NotePropertyValue $FilerInfo.description
				}

				Write-Output $Item
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Get auto-cache" `
				-Context @{ filer = $FilerSerialNumber; vol = $VolumeGuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
