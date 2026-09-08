function Resolve-ImportRow {
	<#
	.SYNOPSIS
		Classifies a CSV row as create or update and builds a splat.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[ValidateSet('Share', 'NfsExport', 'Volume')]
		[string]$Resource,

		[Parameter(Mandatory = $true)]
		$Row
	)

	$CreateCommand = switch ($Resource) {
		'Share' { 'New-NasuniShare' }
		'NfsExport' { 'New-NasuniNfsExport' }
		'Volume' { 'New-NasuniVolume' }
	}
	$UpdateCommand = switch ($Resource) {
		'Share' { 'Set-NasuniShare' }
		'NfsExport' { 'Set-NasuniNfsExport' }
		'Volume' { 'Set-NasuniVolume' }
	}
	$CreateRequired = switch ($Resource) {
		'Share' {
			@('volume_guid', 'filer_serial_number', 'name', 'path')
		}
		'NfsExport' {
			@('volume_guid', 'filer_serial_number', 'name', 'path')
		}
		'Volume' {
			@('filer_serial_number', 'name', 'provider_short_name')
		}
	}

	$Mode = 'Create'
	$ErrorReason = $null
	$Identity = @{}

	if ($Resource -eq 'Volume') {
		$GuidCell = Get-CsvCell -Row $Row -Name 'guid'
		$VolGuidCell = Get-CsvCell -Row $Row -Name 'volume_guid'
		# Both columns map to VolumeGuid. Reject conflicts so column
		# order cannot select the wrong volume.
		if ($GuidCell -and $VolGuidCell -and
			$GuidCell -ne $VolGuidCell) {
			$Mode = 'Error'
			$ErrorReason = (
				"Conflicting values for guid ('$GuidCell') and " +
				"volume_guid ('$VolGuidCell')"
			)
			$Guid = $null
		} else {
			$Guid = if ($GuidCell) { $GuidCell } else { $VolGuidCell }
		}
		$QuotaPop = $null -ne (Get-CsvCell -Row $Row -Name 'quota')
		$RemoteEnabledPop = $null -ne (
			Get-CsvCell -Row $Row -Name 'remote_access_enabled'
		)
		$RemotePermPop = $null -ne (
			Get-CsvCell -Row $Row -Name 'access_permissions'
		)
		$RemotePop = $RemoteEnabledPop -or $RemotePermPop
		if ($Mode -eq 'Error') {
			# Keep classification error from alias conflict.
		} elseif ($Guid) {
			$Mode = 'Update'
			$Identity['guid'] = $true
			$Identity['volume_guid'] = $true
			if ($QuotaPop -and $RemotePop) {
				$Mode = 'Error'
				$ErrorReason = (
					'Volume update cannot set quota and remote ' +
					'access on the same row'
				)
			} elseif (
				($RemoteEnabledPop -and -not $RemotePermPop) -or
				(-not $RemoteEnabledPop -and $RemotePermPop)
			) {
				$Mode = 'Error'
				$ErrorReason = (
					'Volume update requires both ' +
					'remote_access_enabled and access_permissions'
				)
			}
		} elseif ($QuotaPop -or $RemotePop) {
			if ($QuotaPop -and $RemotePop) {
				$Mode = 'Error'
				$ErrorReason = (
					'Volume create cannot set quota and remote ' +
					'access on the same row'
				)
			} elseif (
				($RemoteEnabledPop -and -not $RemotePermPop) -or
				(-not $RemoteEnabledPop -and $RemotePermPop)
			) {
				$Mode = 'Error'
				$ErrorReason = (
					'Volume create requires both ' +
					'remote_access_enabled and access_permissions ' +
					'when setting remote access'
				)
			}
		}
	} else {
		$Id = Get-CsvCell -Row $Row -Name 'id'
		$Vol = Get-CsvCell -Row $Row -Name 'volume_guid'
		$Filer = Get-CsvCell -Row $Row -Name 'filer_serial_number'
		if ($Id) {
			if ($Vol -and $Filer) {
				$Mode = 'Update'
				$Identity['id'] = $true
				$Identity['volume_guid'] = $true
				$Identity['filer_serial_number'] = $true
			} else {
				$Mode = 'Error'
				$Noun = if ($Resource -eq 'Share') { 'Share' } else { 'NFS export' }
				$ErrorReason = (
					"$Noun update requires id, volume_guid, and " +
					'filer_serial_number'
				)
			}
		}
	}

	$EmptySplat = @{}
	$EmptyFollowUp = @{}
	$EmptyOmitted = @()

	if ($Mode -eq 'Error') {
		return New-Object PSObject -Property @{
			Mode          = $Mode
			ErrorReason   = $ErrorReason
			Splat         = $EmptySplat
			FollowUpSplat = $EmptyFollowUp
			Omitted       = $EmptyOmitted
		}
	}

	if ($Mode -eq 'Create') {
		foreach ($Req in $CreateRequired) {
			$ReqCell = Get-CsvCell -Row $Row -Name $Req
			if ($Req -eq 'volume_guid' -and -not $ReqCell) {
				$ReqCell = Get-CsvCell -Row $Row -Name 'guid'
			}
			if ($null -eq $ReqCell) {
				return New-Object PSObject -Property @{
					Mode          = 'Error'
					ErrorReason   = "Required field '$Req' is blank or missing"
					Splat         = $EmptySplat
					FollowUpSplat = $EmptyFollowUp
					Omitted       = $EmptyOmitted
				}
			}
		}
		$Map = Get-CmdletParameterMap -CommandName $CreateCommand
		$CommandName = $CreateCommand
	} else {
		$Map = Get-CmdletParameterMap -CommandName $UpdateCommand
		$CommandName = $UpdateCommand
	}

	$AlwaysSkip = @(
		'username', 'password', 'nmchostname', 'passthru', 'verify',
		'verifytimeoutseconds', 'interactive', 'force', 'validatepath',
		'generatetemplate', 'nocache', 'raw', 'selectfields',
		'links', 'filer_description', 'auth', 'auto_provision_cred'
	)
	$CreateSkip = @('id')
	if ($Resource -eq 'Volume') {
		$CreateSkip += 'guid'
	}
	$VolumeUpdateAllow = @(
		'VolumeGuid', 'Quota', 'RemoteAccessEnabled', 'AccessPermissions'
	)
	$NoClearParams = @(
		'Name', 'Path', 'Id', 'VolumeGuid', 'FilerSerialNumber',
		'Quota', 'AuthAll', 'RemoteAccessEnabled', 'AccessPermissions',
		'ProviderShortName'
	)

	$Splat = @{}
	$FollowUpSplat = @{}
	$Omitted = New-Object System.Collections.Generic.List[string]
	$Cmd = @(
		Get-Command -Name $CommandName -CommandType Function `
			-ErrorAction Stop
	)[0]

	$VolumeSetBodyKeys = @{
		'quota'                 = 'Quota'
		'remote_access_enabled' = 'RemoteAccessEnabled'
		'access_permissions'    = 'AccessPermissions'
	}

	foreach ($Prop in $Row.PSObject.Properties) {
		$CsvName = $Prop.Name
		$Key = $CsvName.ToLowerInvariant()
		$Cell = Get-CsvCell -Row $Row -Name $CsvName
		if ($null -eq $Cell) {
			continue
		}

		if ($Mode -eq 'Create' -and $Resource -eq 'Volume' -and
			$VolumeSetBodyKeys.ContainsKey($Key)) {
			$BodyParam = $VolumeSetBodyKeys[$Key]
			if (Test-ClearSentinel $Cell) {
				return New-Object PSObject -Property @{
					Mode          = 'Error'
					ErrorReason   = (
						"Cannot use #CLEAR on '$CsvName'"
					)
					Splat         = $EmptySplat
					FollowUpSplat = $EmptyFollowUp
					Omitted       = $EmptyOmitted
				}
			}
			$SetCmd = @(
				Get-Command -Name 'Set-NasuniVolume' -CommandType Function `
					-ErrorAction Stop
			)[0]
			$BodyType = $SetCmd.Parameters[$BodyParam].ParameterType
			$BodyValue = $Cell
			if ($BodyType -eq [bool] -or $BodyType -eq [switch]) {
				$BodyValue = Convert-StringToBoolean -String $Cell
			} elseif ($BodyType -eq [int]) {
				# TryParse keeps malformed cells as Mode=Error for
				# this row instead of throwing out of the resolver.
				$ParsedInt = 0
				if (-not [int]::TryParse(
					$Cell,
					[System.Globalization.NumberStyles]::Integer,
					[System.Globalization.CultureInfo]::InvariantCulture,
					[ref]$ParsedInt
				)) {
					return New-Object PSObject -Property @{
						Mode          = 'Error'
						ErrorReason   = (
							"Invalid integer value '$Cell' " +
							"for '$CsvName'"
						)
						Splat         = $EmptySplat
						FollowUpSplat = $EmptyFollowUp
						Omitted       = $EmptyOmitted
					}
				}
				$BodyValue = $ParsedInt
			}
			$FollowUpSplat[$BodyParam] = $BodyValue
			continue
		}

		$SkipAsIdentity = $Identity.ContainsKey($Key)
		if ($AlwaysSkip -contains $Key) {
			if ($Mode -eq 'Update' -and -not $SkipAsIdentity) {
				$Omitted.Add($CsvName)
			}
			continue
		}
		if ($Mode -eq 'Create' -and ($CreateSkip -contains $Key)) {
			continue
		}
		if (-not $Map.ContainsKey($Key)) {
			if ($Mode -eq 'Update' -and -not $SkipAsIdentity) {
				$Omitted.Add($CsvName)
			}
			continue
		}

		$ParamName = $Map[$Key]
		if ($Mode -eq 'Create' -and $Resource -eq 'Volume' -and
			($VolumeUpdateAllow -contains $ParamName)) {
			if ($ParamName -eq 'VolumeGuid') {
				continue
			}
		}
		if ($Mode -eq 'Update' -and $Resource -eq 'Volume') {
			if ($VolumeUpdateAllow -notcontains $ParamName) {
				if (-not $SkipAsIdentity) {
					$Omitted.Add($CsvName)
				}
				continue
			}
		}

		if (Test-ClearSentinel $Cell) {
			if ($NoClearParams -contains $ParamName) {
				return New-Object PSObject -Property @{
					Mode          = 'Error'
					ErrorReason   = (
						"Cannot use #CLEAR on '$CsvName'"
					)
					Splat         = $EmptySplat
					FollowUpSplat = $EmptyFollowUp
					Omitted       = $EmptyOmitted
				}
			}
			$ParamType = $Cmd.Parameters[$ParamName].ParameterType
			if ($ParamType -eq [bool] -or $ParamType -eq [switch] -or
				$ParamType -eq [int]) {
				return New-Object PSObject -Property @{
					Mode          = 'Error'
					ErrorReason   = (
						"Cannot use #CLEAR on '$CsvName'"
					)
					Splat         = $EmptySplat
					FollowUpSplat = $EmptyFollowUp
					Omitted       = $EmptyOmitted
				}
			}
			if ($ParamType.IsArray) {
				$Value = [string[]]@()
			} else {
				$Value = ''
			}
		} else {
			$ParamType = $Cmd.Parameters[$ParamName].ParameterType
			$Value = $Cell
			if ($ParamName -eq 'AuthAll') {
				$AuthAllBoolean = Convert-StringToBoolean `
					-String $Cell -ReturnNullOnFailure
				if ($null -eq $AuthAllBoolean) {
					return New-Object PSObject -Property @{
						Mode          = 'Error'
						ErrorReason   = (
							"Invalid authall value '$Cell'"
						)
						Splat         = $EmptySplat
						FollowUpSplat = $EmptyFollowUp
						Omitted       = $EmptyOmitted
					}
				}
				$Value = if ($AuthAllBoolean) { 'true' } else { 'false' }
			} elseif ($ParamType -eq [bool] -or $ParamType -eq [switch]) {
				$Value = Convert-StringToBoolean -String $Cell
			} elseif ($ParamType -eq [int]) {
				# TryParse keeps malformed cells as Mode=Error for
				# this row instead of throwing out of the resolver.
				$ParsedInt = 0
				if (-not [int]::TryParse(
					$Cell,
					[System.Globalization.NumberStyles]::Integer,
					[System.Globalization.CultureInfo]::InvariantCulture,
					[ref]$ParsedInt
				)) {
					return New-Object PSObject -Property @{
						Mode          = 'Error'
						ErrorReason   = (
							"Invalid integer value '$Cell' " +
							"for '$CsvName'"
						)
						Splat         = $EmptySplat
						FollowUpSplat = $EmptyFollowUp
						Omitted       = $EmptyOmitted
					}
				}
				$Value = $ParsedInt
			}
		}

		if ($Mode -eq 'Create' -and $Resource -eq 'Volume' -and
			($VolumeUpdateAllow -contains $ParamName) -and
			$ParamName -ne 'VolumeGuid') {
			$FollowUpSplat[$ParamName] = $Value
			continue
		}

		# Reject conflicting CSV aliases that map to the same
		# parameter (for example guid vs volume_guid).
		if ($Splat.ContainsKey($ParamName) -and
			[string]$Splat[$ParamName] -ne [string]$Value) {
			return New-Object PSObject -Property @{
				Mode          = 'Error'
				ErrorReason   = (
					"Conflicting values for parameter " +
					"'$ParamName' from CSV column '$CsvName'"
				)
				Splat         = $EmptySplat
				FollowUpSplat = $EmptyFollowUp
				Omitted       = $EmptyOmitted
			}
		}

		$Splat[$ParamName] = $Value
	}

	if ($Resource -eq 'Volume' -and $Mode -eq 'Update') {
		$HasQuota = $Splat.ContainsKey('Quota')
		$HasRemoteEnabled = $Splat.ContainsKey('RemoteAccessEnabled')
		$HasRemotePerm = $Splat.ContainsKey('AccessPermissions')
		if (-not $HasQuota -and -not ($HasRemoteEnabled -and $HasRemotePerm)) {
			return New-Object PSObject -Property @{
				Mode          = 'Error'
				ErrorReason   = (
					'Volume update requires quota or a complete ' +
					'remote access pair (remote_access_enabled and ' +
					'access_permissions)'
				)
				Splat         = $EmptySplat
				FollowUpSplat = $EmptyFollowUp
				Omitted       = $EmptyOmitted
			}
		}
	}

	$UniqueOmitted = @($Omitted | Select-Object -Unique)

	return New-Object PSObject -Property @{
		Mode          = $Mode
		ErrorReason   = $null
		Splat         = $Splat
		FollowUpSplat = $FollowUpSplat
		Omitted       = $UniqueOmitted
	}
}
