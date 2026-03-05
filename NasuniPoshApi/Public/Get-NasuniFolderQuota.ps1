function Get-NasuniFolderQuota {
	<#
	.SYNOPSIS
		Retrieves folder quota information from the Nasuni Management
		Console (NMC).

	.DESCRIPTION
		Queries the NMC API to gather folder quota information and
		outputs standard PowerShell objects to the pipeline. Handles
		credential caching, API tokens, JSON formatting, throttling,
		and pagination automatically.

		Optionally filter by volume or quota ID. Each output
		object is enriched with a filer_description property
		(unless -Raw is specified) and tagged with PSTypeName
		Nasuni.FolderQuota.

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
		Optional. The GUID of a Nasuni volume to filter quotas.
		When omitted, returns folder quotas across all volumes.
		Required when Id is specified.

	.PARAMETER Id
		Optional. The numeric ID of a specific folder quota. When
		specified, returns only that quota. Requires VolumeGuid.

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
		Get-NasuniFolderQuota -NmcHostname nmc.example.com `
			-UserName admin

		Retrieves all folder quotas from the specified NMC.

	.EXAMPLE
		Get-NasuniFolderQuota -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0'

		Retrieves folder quotas for a specific volume.

	.EXAMPLE
		Get-NasuniFolderQuota -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-Id 15

		Retrieves a single folder quota by its numeric ID.

	.OUTPUTS
		PSObject
		Nasuni.FolderQuota
		Folder quota objects with properties returned by the NMC
		API, plus filer_description (unless -Raw is specified).

	.NOTES
		Snake_case alias volume_guid is supported for backward
		compatibility.

	.LINK
		Set-NasuniFolderQuota

	.LINK
		New-NasuniFolderQuota

	.LINK
		Remove-NasuniFolderQuota

	.LINK
		Export-NasuniFolderQuota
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

		[string]$Id,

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
		if ($Id -and -not $VolumeGuid) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Get folder quota" `
				-Context @{ reason = "VolumeGuid is required when Id is specified" }
			Write-Error $ErrorMsg
			return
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

		if ($Id) {
			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/folder-quotas/$Id/"

			Write-Verbose "Getting folder quota $Id from $NmcHostname..."
			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $GetUri
				Method       = 'Get'
				ErrorAction  = 'Stop'
			}
			$Object = Invoke-NasuniRestMethod @RestParams

			$Output = $Object
			$Output.PSObject.TypeNames.Insert(0, 'Nasuni.FolderQuota')

			if (-not $Raw) {
				$FilerInfo = $FilerLookup[$Object.filer_serial_number]
				$Output | Add-Member -NotePropertyName filer_description `
					-NotePropertyValue $FilerInfo.description
			}

			$Output | Select-Object $SelectFields | Write-Output
		} else {
			$VolumeGuidOption = $null
			if ($VolumeGuid) {
				$VolumeGuidOption = "$VolumeGuid/"
			}

			$GetUri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$($VolumeGuidOption)folder-quotas/" +
				"?${LimitQuery}offset=0"

			Write-Verbose "Getting folder quota list from $NmcHostname..."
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

			foreach ($Object in $ObjectList.items) {
				$Output = $Object
				$Output.PSObject.TypeNames.Insert(0, 'Nasuni.FolderQuota')

				if (-not $Raw) {
					$FilerInfo = $FilerLookup[$Object.filer_serial_number]
					$Output | Add-Member -NotePropertyName filer_description `
						-NotePropertyValue $FilerInfo.description
				}

				$Output | Select-Object $SelectFields | Write-Output
			}
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get folder quota" `
			-Context @{
				nmc = $NmcHostname
				vol = $VolumeGuid
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
