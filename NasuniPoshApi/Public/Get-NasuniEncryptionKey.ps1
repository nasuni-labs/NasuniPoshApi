function Get-NasuniEncryptionKey {
	<#
	.SYNOPSIS
		Lists encryption keys stored for Edge Appliances.

	.DESCRIPTION
		Reads encryption-key records. Key material is removed from
		the output, including when -Raw is set. Pass -EncryptionKeyId
		with the appliance serial to read one record.
	.PARAMETER FilerSerialNumber
		Edge Appliance serial. Omit it to list every appliance.

	.PARAMETER EncryptionKeyId
		Key record identifier. Requires -FilerSerialNumber.

	.EXAMPLE
		Get-NasuniEncryptionKey -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial

		Lists key records for one appliance without key material.

	.EXAMPLE
		Get-NasuniVolumeConnection -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid |
			Get-NasuniEncryptionKey -NmcHostname nmc.example.com `
				-UserName admin

		Lists key records for each appliance connected to
		that volume. Key material is not included.

	.OUTPUTS

		Nasuni.EncryptionKey. Key records with key material removed.

	.LINK

		New-NasuniEncryptionKey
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
		[Alias('encryption_key_id', 'id')]
		[string]$EncryptionKeyId,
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
		$TypeName = 'Nasuni.EncryptionKey'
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
		if ($EncryptionKeyId -and -not $FilerSerialNumber) {
			$ArgEx = New-Object System.ArgumentException(
				'EncryptionKeyId requires FilerSerialNumber.')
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
			if ($EncryptionKeyId) {
				$Encoded = [uri]::EscapeDataString($EncryptionKeyId)
				$Relative = "filers/$FilerSerialNumber/" +
					"encryption-keys/$Encoded/"
				$IsDetail = $true
				$GetUri = $Base + $Relative
			} elseif ($FilerSerialNumber) {
				$Relative = "filers/$FilerSerialNumber/encryption-keys/"
				$GetUri = $Base + $Relative + "?${LimitQuery}offset=0"
			} else {
				$Relative = "filers/encryption-keys/"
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
				foreach ($SecretName in @('key_file', 'passphrase', 'private_key', 'key')) {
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
				-Action "Get encryption key" `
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
