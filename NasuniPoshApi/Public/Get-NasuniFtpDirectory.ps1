function Get-NasuniFtpDirectory {
	<#
	.SYNOPSIS
		Lists FTP directories published on volumes.

	.DESCRIPTION
		Reads FTP directory configuration for every volume, one
		volume, or one volume on one Edge Appliance. Pass
		-FtpDirectoryId with both identifiers to read one directory.
	.PARAMETER VolumeGuid
		Volume to list. Omit it to list every volume.

	.PARAMETER FilerSerialNumber
		Edge Appliance serial. Requires -VolumeGuid.

	.PARAMETER FtpDirectoryId
		One FTP directory. Requires the volume and the appliance.

	.EXAMPLE
		Get-NasuniFtpDirectory -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid

		Lists FTP directories on one volume.

	.EXAMPLE
		Get-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin |
			Get-NasuniFtpDirectory -NmcHostname nmc.example.com `
				-UserName admin

		Lists FTP directories for each volume.

	.OUTPUTS

		Nasuni.FtpDirectory. FTP directory objects from the NMC.

	.LINK

		Get-NasuniFtpClient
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
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('ftpdir_id', 'id')]
		[string]$FtpDirectoryId,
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
		$TypeName = 'Nasuni.FtpDirectory'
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
		if ($FilerSerialNumber -and -not $VolumeGuid) {
			$ArgEx = New-Object System.ArgumentException(
				'FilerSerialNumber requires VolumeGuid.')
			$Err = New-Object System.Management.Automation.ErrorRecord(
				$ArgEx, 'VolumeRequired',
				([System.Management.Automation.ErrorCategory]::InvalidArgument),
				$null)
			$PSCmdlet.ThrowTerminatingError($Err)
		}
		if ($FtpDirectoryId -and -not $FilerSerialNumber) {
			$ArgEx = New-Object System.ArgumentException(
				'FtpDirectoryId requires VolumeGuid and FilerSerialNumber.')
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
			if ($FtpDirectoryId) {
				$Encoded = [uri]::EscapeDataString($FtpDirectoryId)
				$Relative = "volumes/$VolumeGuid/filers/" +
					"$FilerSerialNumber/ftp-directories/$Encoded/"
				$IsDetail = $true
				$GetUri = $Base + $Relative
			} elseif ($VolumeGuid -and $FilerSerialNumber) {
				$Relative = "volumes/$VolumeGuid/filers/" +
					"$FilerSerialNumber/ftp-directories/"
				$GetUri = $Base + $Relative + "?${LimitQuery}offset=0"
			} elseif ($VolumeGuid) {
				$Relative = "volumes/$VolumeGuid/filers/ftp-directories/"
				$GetUri = $Base + $Relative + "?${LimitQuery}offset=0"
			} else {
				$Relative = "volumes/filers/ftp-directories/"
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
				-Action "Get FTP directory" `
				-Context @{
					nmc = $NmcHostname
					vol = $VolumeGuid
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
	}
