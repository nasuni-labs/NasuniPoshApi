function Get-NasuniAmqpDestination {
	<#
	.SYNOPSIS
		Lists AMQP audit destinations on Edge Appliances.

	.DESCRIPTION
		Reads audit destinations that forward filer events to an
		AMQP broker. Available on Edge Appliance 8.5 and later.
		Password and CA certificate values are removed from the
		output. Specify -Name with -FilerSerialNumber to read one
		destination.
	.PARAMETER FilerSerialNumber
		Edge Appliance serial. Omit it to list every appliance.

	.PARAMETER Name
		Destination name. Requires -FilerSerialNumber.

	.EXAMPLE
		Get-NasuniAmqpDestination -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial |
			Select-Object name, hostname, port

		Lists audit destinations on one appliance.

	.OUTPUTS

		Nasuni.AmqpDestination. Destination objects without secrets.

	.LINK

		New-NasuniAmqpDestination
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ValueFromPipeline = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Name,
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

	begin {
		if (-not $UserName) {
			$Saved = Get-Password -SavePassword `
				-ApplicationName "NasuniPoshApi"
			$UserName = $Saved.UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString `
				-UserName $UserName
		}
		if ($First -and $Last) {
			$ArgEx = New-Object System.ArgumentException(
				'-First and -Last cannot be used together.')
			$Err = New-Object System.Management.Automation.ErrorRecord(
				$ArgEx,
				'MutuallyExclusiveParameters',
				([System.Management.Automation.ErrorCategory]::InvalidArgument),
				$null)
			$PSCmdlet.ThrowTerminatingError($Err)
		}
		$EffectiveLimit = if ($PageSize -gt 0) { $PageSize }
			elseif ($First) { $First }
			else { 0 }
		$LimitQuery = if ($EffectiveLimit -gt 0) {
			"limit=$EffectiveLimit&"
		} else { '' }
		$TypeName = 'Nasuni.AmqpDestination'
		$FilerLookup = $null
		if (-not $Raw) {
			$LookupParams = @{
				NmcHostname = $NmcHostname
				UserName    = $UserName
				Password    = $Password
			}
			if ($NoCache) {
				$LookupParams['MaxCacheAgeSeconds'] = 0
			}
			$FilerLookup = Get-FilerLookup @LookupParams
		}
		}

		process {
		if ($Name -and -not $FilerSerialNumber) {
			$ArgEx = New-Object System.ArgumentException(
				'Name requires FilerSerialNumber.')
			$Err = New-Object System.Management.Automation.ErrorRecord(
				$ArgEx, 'FilerRequired',
				([System.Management.Automation.ErrorCategory]::InvalidArgument),
				$null)
			$PSCmdlet.ThrowTerminatingError($Err)
		}
		try {
			$Base = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/"
			$IsDetail = $false
			if ($Name) {
				$Encoded = [uri]::EscapeDataString($Name)
				$Relative = "filers/$FilerSerialNumber/" +
					"amqp-audit-destinations/$Encoded"
				$IsDetail = $true
				$GetUri = $Base + $Relative
			} elseif ($FilerSerialNumber) {
				$Relative = "filers/$FilerSerialNumber/" +
					"amqp-audit-destinations/"
				$GetUri = $Base + $Relative + "?${LimitQuery}offset=0"
			} else {
				$Relative = "filers/amqp-audit-destinations/"
				$GetUri = $Base + $Relative + "?${LimitQuery}offset=0"
			}
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $GetUri
				Method      = 'Get'
				ErrorAction = 'Stop'
			}
			if ($First) { $RestParams['MaxItems'] = $First }
			if ($Last) { $RestParams['TailItems'] = $Last }
			$Result = Invoke-NasuniRestMethod @RestParams
			if ($IsDetail) {
				$Items = @($Result)
			} elseif ($Result -and
				$Result.PSObject.Properties['items']) {
				$Items = $Result.items
			} else {
				$Items = @($Result)
			}

			foreach ($Object in @($Items)) {
				if ($null -eq $Object) { continue }
				$Output = $Object
				$Output.PSObject.TypeNames.Insert(0, $TypeName)
				foreach ($SecretName in @('password', 'ca_cert')) {
					if ($Output.PSObject.Properties[$SecretName]) {
						$Output.PSObject.Properties.Remove($SecretName)
					}
				}
				if (-not $Raw -and
					$Output.PSObject.Properties['filer_serial_number']) {
					$FilerInfo = $FilerLookup[$Output.filer_serial_number]
					$Description = $null
					if ($FilerInfo) {
						$Description = $FilerInfo.description
					}
					$Output | Add-Member `
					-NotePropertyName filer_description `
					-NotePropertyValue $Description `
					-Force
				}
				$Output | Select-Object $SelectFields | Write-Output
			}
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Get AMQP destination" `
				-Context @{
					nmc = $NmcHostname
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
	}
