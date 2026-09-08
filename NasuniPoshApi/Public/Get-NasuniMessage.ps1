function Get-NasuniMessage {
	<#
	.SYNOPSIS
		Retrieves messages from the Nasuni Management Console
		(NMC).

	.DESCRIPTION
		Queries the NMC API to gather message information and
		outputs standard PowerShell objects to the pipeline.
		Messages track the status of writes (POST, PATCH, DELETE)
		sent to Nasuni Edge Appliances.

		Handles credential caching, API tokens, JSON formatting,
		throttling, and pagination automatically. Optionally
		filter results client-side by status, filer, or date.
		Each output object is enriched with a filer_description
		property (unless -Raw is specified) and tagged with
		PSTypeName Nasuni.Message.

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

	.PARAMETER Id
		Optional. The ID of a specific message. When specified,
		returns only that message.

	.PARAMETER Status
		Optional. One or more status values to include in the
		output (e.g., 'failure', 'pending'). Valid values:
		synced, pending, failure. When omitted, returns all
		statuses.

	.PARAMETER FilerSerialNumber
		Optional. Serial number of a Nasuni Edge Appliance to
		filter messages.

	.PARAMETER After
		Optional. Only return messages with a send_time after
		this DateTime value.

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
		Get-NasuniMessage -NmcHostname nmc.example.com `
			-UserName admin -Status failure

		Retrieves all failed messages.

	.EXAMPLE
		Get-NasuniMessage -NmcHostname nmc.example.com `
			-UserName admin -Status failure,pending

		Retrieves all failed and pending messages.

	.EXAMPLE
		Get-NasuniMessage -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80'

		Retrieves all messages for a specific NEA.

	.OUTPUTS
		PSObject
		Nasuni.Message
		Message objects with properties returned by the NMC API,
		plus filer_description (unless -Raw is specified).

	.NOTES
		Snake_case alias filer_serial_number matches the API
		property name for pipeline binding.

	.LINK
		Get-NasuniNotification
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[string]$Id,

		[ValidateSet('synced', 'pending', 'failure')]
		[string[]]$Status,

		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[DateTime]$After,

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
		$BasePath = "https://$NmcHostname/api/" +
			"$($script:ModuleConstants.NmcApiVersion)/" +
			"messages/"

		if ($Id) {
			$GetUri = "${BasePath}$Id/"
			Write-Verbose (
				"Getting message '$Id' from " +
				"$NmcHostname..."
			)
		} else {
			$GetUri = "${BasePath}?${LimitQuery}offset=0"
			Write-Verbose (
				"Getting message list from " +
				"$NmcHostname..."
			)
		}

		$RestParams = @{
			Hostname    = $NmcHostname
			UserName    = $UserName
			Password    = $Password
			Uri         = $GetUri
			Method      = 'Get'
			ErrorAction = 'Stop'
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
			if ($Status -and
				$Object.status -notin $Status) {
				continue
			}

			if ($FilerSerialNumber -and
				$Object.filer_serial_number -ne $FilerSerialNumber) {
				continue
			}

			if ($After) {
				$SendDate = [DateTime]::Parse($Object.send_time)
				if ($SendDate -le $After) { continue }
			}

			$Output = $Object
			$Output.PSObject.TypeNames.Insert(
				0, 'Nasuni.Message')

			if (-not $Raw) {
				$FilerInfo =
					$FilerLookup[$Object.filer_serial_number]
				$Output | Add-Member `
					-NotePropertyName filer_description `
					-NotePropertyValue $FilerInfo.description
			}

			$Output | Select-Object $SelectFields |
				Write-Output
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get message" `
			-Context @{
				nmc = $NmcHostname
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
