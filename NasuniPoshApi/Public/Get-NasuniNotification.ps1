function Get-NasuniNotification {
	<#
	.SYNOPSIS
		Retrieves notifications from the Nasuni Management Console
		(NMC).

	.DESCRIPTION
		Queries the NMC API to gather notification information and
		outputs standard PowerShell objects to the pipeline. Handles
		credential caching, API tokens, JSON formatting, throttling,
		and pagination automatically.

		Optionally filter results client-side by priority level,
		origin, date, or acknowledgement status. Each output object
		is tagged with PSTypeName Nasuni.Notification.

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
		Optional. The numeric ID of a specific notification.
		When specified, returns only that notification.

	.PARAMETER Priority
		Optional. One or more priority levels to include in the
		output (e.g., 'error', 'warning'). Valid values: noop,
		alert, admin, error, warning, info. When omitted, returns
		all priorities.

	.PARAMETER Origin
		Optional. Filter notifications by origin (filer
		description or NMC). Uses a wildcard match so partial
		names work.

	.PARAMETER After
		Optional. Only return notifications with a date after
		this DateTime value.

	.PARAMETER Unacknowledged
		When specified, only returns notifications that have not
		been acknowledged.

	.PARAMETER SelectFields
		A list of property names to include in the output.
		Defaults to "*" (all fields).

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
		Get-NasuniNotification -NmcHostname nmc.example.com `
			-UserName admin -Priority error,warning

		Retrieves all error and warning notifications.

	.EXAMPLE
		Get-NasuniNotification -NmcHostname nmc.example.com `
			-UserName admin -Unacknowledged

		Retrieves all unacknowledged notifications.

	.EXAMPLE
		Get-NasuniNotification -NmcHostname nmc.example.com `
			-UserName admin -After (Get-Date).AddHours(-1)

		Retrieves notifications from the last hour.

	.OUTPUTS
		PSObject
		Nasuni.Notification
		Notification objects with properties returned by the NMC
		API.

	.LINK
		Get-NasuniMessage
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[int]$Id,

		[ValidateSet('noop', 'alert', 'admin',
			'error', 'warning', 'info')]
		[string[]]$Priority,

		[string]$Origin,

		[DateTime]$After,

		[switch]$Unacknowledged,

		$SelectFields = "*",

		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last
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
			"notifications/"

		if ($Id) {
			$GetUri = "${BasePath}$Id/"
			Write-Verbose (
				"Getting notification '$Id' from " +
				"$NmcHostname..."
			)
		} else {
			$GetUri = "${BasePath}?${LimitQuery}offset=0"
			Write-Verbose (
				"Getting notification list from " +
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

		foreach ($Object in $Items) {
			if ($Priority -and
				$Object.priority -notin $Priority) {
				continue
			}

			if ($Unacknowledged -and $Object.acknowledged) {
				continue
			}

			if ($Origin -and
				$Object.origin -notlike "*$Origin*") {
				continue
			}

			if ($After) {
				$NotifDate = [DateTime]::Parse($Object.date)
				if ($NotifDate -le $After) { continue }
			}

			$Output = $Object
			$Output.PSObject.TypeNames.Insert(
				0, 'Nasuni.Notification')

			$Output | Select-Object $SelectFields |
				Write-Output
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get notification" `
			-Context @{
				nmc = $NmcHostname
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
