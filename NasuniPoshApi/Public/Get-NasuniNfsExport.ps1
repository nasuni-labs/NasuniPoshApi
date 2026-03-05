function Get-NasuniNfsExport {
	<#
	.SYNOPSIS
		Retrieves NFS export information from the Nasuni Management
		Console (NMC).

	.DESCRIPTION
		Queries the NMC API to gather NFS export information and
		outputs standard PowerShell objects to the pipeline. Handles
		credential caching, API tokens, JSON formatting, throttling,
		and pagination automatically.

		Optionally filter by volume, Nasuni Edge Appliance (NEA),
		or export ID. Each output object is enriched with a
		filer_description property (unless -Raw is specified)
		and tagged with PSTypeName Nasuni.NfsExport.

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
		Optional. The GUID of a Nasuni volume to filter exports.
		When omitted, returns exports across all volumes.

	.PARAMETER FilerSerialNumber
		Optional. Serial number of a Nasuni Edge Appliance to
		filter exports. Requires VolumeGuid when specified.

	.PARAMETER Id
		Optional. The numeric ID of a specific export. When
		specified, returns only that export.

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
		Get-NasuniNfsExport -NmcHostname nmc.example.com `
			-UserName admin

		Retrieves all NFS exports from the specified NMC.

	.EXAMPLE
		Get-NasuniNfsExport -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'

		Retrieves NFS exports for a specific volume.

	.EXAMPLE
		Get-NasuniNfsExport -NmcHostname nmc.example.com `
			-UserName admin -Id 42

		Retrieves a single NFS export by its numeric ID.

	.OUTPUTS
		PSObject
		Nasuni.NfsExport
		Export objects with properties returned by the NMC API,
		plus filer_description (unless -Raw is specified).

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number
		match API property names for pipeline binding.

	.LINK
		Set-NasuniNfsExport

	.LINK
		New-NasuniNfsExport

	.LINK
		Remove-NasuniNfsExport

	.LINK
		Export-NasuniNfsExport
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

		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[int]$Id,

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
		$VolumeGuidOption = $null
		$FilerOption = $null

		if ($VolumeGuid) {
			$VolumeGuidOption = "$VolumeGuid/"
		}

		if ($FilerSerialNumber) {
			$FilerOption = "$FilerSerialNumber/"
		}

		$BasePath = "https://$NmcHostname/api/" +
			"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
			"$($VolumeGuidOption)filers/" +
			"$($FilerOption)exports/"

		if ($Id) {
			$GetUri = "${BasePath}$Id/"
			Write-Verbose "Getting NFS export '$Id' from $NmcHostname..."
		} else {
			$GetUri = "${BasePath}?${LimitQuery}offset=0"
			Write-Verbose "Getting NFS export list from $NmcHostname..."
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
		$Items = if ($Id) { @($Result) } else { $Result.items }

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
			$Output.PSObject.TypeNames.Insert(0, 'Nasuni.NfsExport')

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
			-Action "Get NFS export" `
			-Context @{
				nmc = $NmcHostname
				vol = $VolumeGuid
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
