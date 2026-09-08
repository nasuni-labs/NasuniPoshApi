function Get-NasuniVolume {
	<#
	.SYNOPSIS
		Retrieves volume information from the Nasuni Management
		Console (NMC).

	.DESCRIPTION
		Queries the NMC API to gather Nasuni volume information
		and outputs standard PowerShell objects to the pipeline.
		Handles credential caching, API tokens, JSON formatting,
		throttling, and pagination automatically.

		Each output object is enriched with a filer_description
		property (unless -Raw is specified) and tagged with
		PSTypeName Nasuni.Volume. Use -IncludeAccessibleData
		to add the accessible_data property (requires an extra
		API call per volume).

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
		Optional. The GUID of a specific volume. When omitted,
		returns all volumes.

	.PARAMETER SelectFields
		A list of property names to include in the output.
		Defaults to "*" (all fields).

	.PARAMETER Raw
		When specified, skips all default enrichment
		(filer_description). Can be combined with
		-IncludeAccessibleData to add only accessible_data.

	.PARAMETER IncludeAccessibleData
		When specified, adds an accessible_data property to each
		volume by making an extra API call to the volume-filer
		settings endpoint per volume. This is opt-in because it
		adds N API calls (one per volume). Works independently
		of -Raw.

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
		Get-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin

		Retrieves all volumes from the specified NMC.

	.EXAMPLE
		Get-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0'

		Retrieves a specific volume by GUID.

	.OUTPUTS
		PSObject
		Nasuni.Volume
		Volume objects with properties returned by the NMC API,
		plus filer_description (unless -Raw) and
		accessible_data (when -IncludeAccessibleData).

	.NOTES
		Snake_case alias volume_guid is supported for backward
		compatibility.

	.LINK
		Set-NasuniVolume

	.LINK
		New-NasuniVolume

	.LINK
		Export-NasuniVolume
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		$SelectFields = "*",

		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last,

		[switch]$Raw,

		[switch]$IncludeAccessibleData,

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
		if ($VolumeGuid) {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)" +
				"/volumes/$VolumeGuid/"
			Write-Verbose "Getting volume '$VolumeGuid' from $NmcHostname..."
		} else {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"?${LimitQuery}offset=0"
			Write-Verbose "Getting volume list from $NmcHostname..."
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
		$VolumeItems = if ($VolumeGuid) { @($Result) } else { $Result.items }

		if (-not $Raw) {
			$LookupParams = @{
				NmcHostname = $NmcHostname
				UserName    = $UserName
				Password    = $Password
			}
			if ($NoCache) { $LookupParams['MaxCacheAgeSeconds'] = 0 }
			$FilerLookup = Get-FilerLookup @LookupParams
		}

		foreach ($Object in $VolumeItems) {
			$Output = $Object
			$Output.PSObject.TypeNames.Insert(0, 'Nasuni.Volume')

			if (-not $Raw) {
				$FilerInfo = $FilerLookup[$Object.Filer_Serial_Number]
				$Output | Add-Member -NotePropertyName filer_description `
					-NotePropertyValue $FilerInfo.description
			}

			if ($IncludeAccessibleData) {
				$ObjectFilerUri = "https://$NmcHostname/api/" +
					"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
					"$($Object.guid)/filers/" +
					"$($Object.Filer_Serial_Number)/"
				Write-Verbose (
					"Getting volume-NEA info for " +
					"$($Object.name)..."
				)
				$RestParams = @{
					Hostname     = $NmcHostname
					UserName     = $UserName
					Password     = $Password
					Uri          = $ObjectFilerUri
					Method       = 'Get'
					ErrorAction  = 'Stop'
				}
				$ObjectInfo = Invoke-NasuniRestMethod @RestParams
				$Output | Add-Member -NotePropertyName accessible_data `
					-NotePropertyValue $ObjectInfo.status.accessible_data
			}

			$Output | Select-Object $SelectFields | Write-Output
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get volume" `
			-Context @{
				nmc = $NmcHostname
				vol = $VolumeGuid
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
