function Get-NasuniBlockedIpAddress {
	<#
	.SYNOPSIS
		Lists blocked IP address values on Edge Appliances.

	.DESCRIPTION
		Reads IP address values the appliance refuses as a source.
		This is separate from blocked clients. IP blocking
		requires Edge 9.9 and NMC 25.2 or later. Username
		blocking requires Edge 10.1 and NMC 25.2 or later.
	.PARAMETER FilerSerialNumber
		Edge Appliance serial. Omit it to list every appliance.

	.PARAMETER BlockedIp
		One blocked IP address. Requires -FilerSerialNumber.

	.EXAMPLE
		Get-NasuniBlockedIpAddress -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial

		Lists blocked IP address values on one appliance.

	.EXAMPLE
		Get-NasuniBlockedIpAddress -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial |
			Remove-NasuniBlockedIpAddress `
				-NmcHostname nmc.example.com -UserName admin `
				-Confirm:$false

		Unblocks every source IP address on that appliance.
		The address and the appliance serial come from the pipeline.

	.OUTPUTS

		Nasuni.BlockedIp. Blocked IP address objects from the NMC.

	.LINK

		New-NasuniBlockedIpAddress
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
		[Alias('blocked_ip', 'ip_address')]
		[string]$BlockedIp,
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
		$TypeName = 'Nasuni.BlockedIp'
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
		if ($BlockedIp -and -not $FilerSerialNumber) {
			$ArgEx = New-Object System.ArgumentException(
				'BlockedIp requires FilerSerialNumber.')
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
			if ($BlockedIp) {
				$Encoded = [uri]::EscapeDataString($BlockedIp)
				$Relative = "filers/$FilerSerialNumber/blocked-sources/ip-addresses/$Encoded/"
				$IsDetail = $true
				$GetUri = $Base + $Relative
			} elseif ($FilerSerialNumber) {
				$Relative = "filers/$FilerSerialNumber/blocked-sources/ip-addresses/"
				$GetUri = $Base + $Relative + "?${LimitQuery}offset=0"
			} else {
				$Relative = "filers/blocked-sources/ip-addresses/"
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
				-Action "Get blocked IP address" `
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
