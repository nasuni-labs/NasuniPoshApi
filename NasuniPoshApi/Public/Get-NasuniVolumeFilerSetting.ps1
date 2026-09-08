function Get-NasuniVolumeFilerSetting {
	<#
	.SYNOPSIS
		Retrieves volume-NEA settings from the Nasuni Management
		Console (NMC).

	.DESCRIPTION
		Queries the NMC API to gather volume-NEA configuration
		including auditing, snapshot schedule, and sync schedule
		settings. Outputs standard PowerShell objects to the
		pipeline. Handles credential caching, API tokens, JSON
		formatting, throttling, and pagination automatically.

		Optionally filter by Nasuni Edge Appliance (NEA) serial
		number. Each output object is enriched with a
		filer_description property (unless -Raw is specified)
		and tagged with PSTypeName Nasuni.VolumeFilerSetting.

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

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume. Required.

	.PARAMETER FilerSerialNumber
		Optional. Serial number of a specific Nasuni Edge
		Appliance. When omitted, returns settings for all NEAs
		connected to the volume.

	.PARAMETER SelectFields
		A list of property names to include in the output.
		Defaults to "*" (all fields).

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
		Get-NasuniVolumeFilerSetting `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0'

		Retrieves settings for all NEAs connected to the
		specified volume.

	.EXAMPLE
		Get-NasuniVolumeFilerSetting `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80'

		Retrieves settings for a specific volume-NEA pair.

	.OUTPUTS
		Nasuni.VolumeFilerSetting
		Volume-NEA setting objects with properties returned by
		the NMC API (including auditing, snapshot_schedule, and
		sync_schedule sub-objects), plus filer_description
		(unless -Raw is specified).

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number
		match API property names for pipeline binding.

	.LINK
		Set-NasuniVolumeFilerSetting

	.LINK
		Export-NasuniVolumeFilerSetting
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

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
		if ($FilerSerialNumber) {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/"
		} else {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/?${LimitQuery}offset=0"
		}

		Write-Verbose "Getting volume-NEA settings from $NmcHostname..."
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
		$ObjectList = Invoke-NasuniRestMethod @RestParams
		$Items = if ($FilerSerialNumber) { @($ObjectList) } else { $ObjectList.items }

		if (-not $Raw) {
			$LookupParams = @{
				NmcHostname = $NmcHostname
				UserName    = $UserName
				Password    = $Password
			}
			if ($NoCache) { $LookupParams['MaxCacheAgeSeconds'] = 0 }
			$FilerLookup = Get-FilerLookup @LookupParams
		}

		foreach ($Object in $Items) {
			$Output = $Object
			$Output.PSObject.TypeNames.Insert(0, 'Nasuni.VolumeFilerSetting')

			if (-not $Raw) {
				$FilerInfo = $FilerLookup[$Object.Filer_Serial_Number]
				$Output | Add-Member -NotePropertyName filer_description `
					-NotePropertyValue $FilerInfo.description
			}

			$Output | Select-Object $SelectFields | Write-Output
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get volume-NEA setting" `
			-Context @{
				nmc   = $NmcHostname
				vol   = $VolumeGuid
				filer = $FilerSerialNumber
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
