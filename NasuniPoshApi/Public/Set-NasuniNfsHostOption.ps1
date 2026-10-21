function Set-NasuniNfsHostOption {
	<#
	.SYNOPSIS
		Updates one NFS host option.

	.DESCRIPTION
		Updates fields you pass. Fields you omit stay as they are.
		Requires NMC 21.2 or later. -HostOptionId selects the
		option. -ExportId selects the export.
	.PARAMETER HostOptionId
		Host option to update.
	.PARAMETER VolumeGuid
		Volume that owns the export.

	.PARAMETER FilerSerialNumber
		Edge Appliance that owns the export.

	.PARAMETER ExportId
		NFS export to update. Not a host-option id.

	.PARAMETER ReadOnly
		When true, clients cannot change files on the export.

	.PARAMETER HostSpec
		Hosts allowed to use this option. The default is *.

	.PARAMETER AccessMode
		root_squash, no_root_squash, or all_squash.

	.PARAMETER PerfMode
		sync, async, or no_wdelay.

	.PARAMETER SecOptions
		One or more of sys, krb5, krb5i, and krb5p. A blank
		value leaves the list unchanged. #CLEAR removes it.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		Set-NasuniNfsHostOption -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial -ExportId $ExportId `
			-HostOptionId $OptionId -ReadOnly $true -Verify

		Makes that host option read-only and waits.

	.EXAMPLE
		Get-NasuniNfsHostOption -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial -ExportId $ExportId |
			ForEach-Object {
				Set-NasuniNfsHostOption `
					-NmcHostname nmc.example.com -UserName admin `
					-VolumeGuid $VolumeGuid `
					-FilerSerialNumber $Serial `
					-ExportId $ExportId -HostOptionId $_.id `
					-ReadOnly $true -Verify
			}

		Makes each host option on that export read-only.
		The option id is passed explicitly.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniNfsHostOption
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('export_id')]
		[string]$ExportId,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('host_option_id')]
		[string]$HostOptionId,

		# The API field is readonly. An alias of that name matches
		# this parameter and PowerShell 5.1 rejects every call.
		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$ReadOnly,

		# No hostspec alias. It matches this parameter name, and
		# PowerShell 5.1 then rejects every call that sets it.
		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$HostSpec,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('access_mode')]
		[ValidateSet('root_squash', 'no_root_squash', 'all_squash')]
		[string]$AccessMode,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('perf_mode')]
		[ValidateSet('sync', 'async', 'no_wdelay')]
		[string]$PerfMode,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('sec_options')]
		[string[]]$SecOptions,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru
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
	}

	process {
		try {
			$BodyObject = @{}
			if ($PSBoundParameters.ContainsKey('ReadOnly')) {
				$BodyObject['readonly'] = [bool]$ReadOnly
			}
			if ($PSBoundParameters.ContainsKey('HostSpec')) {
				$BodyObject['hostspec'] = $HostSpec
			}
			if ($PSBoundParameters.ContainsKey('AccessMode')) {
				$BodyObject['access_mode'] = $AccessMode
			}
			if ($PSBoundParameters.ContainsKey('PerfMode')) {
				$BodyObject['perf_mode'] = $PerfMode
			}
			if ($PSBoundParameters.ContainsKey('SecOptions')) {
				$SecList = Resolve-SecOptions -InputObject $SecOptions `
					-Cmdlet $PSCmdlet
				if ($null -ne $SecList) {
					$BodyObject['sec_options'] = @($SecList)
				}
			}
			if ($BodyObject.Count -eq 0) {
				Write-Error 'Specify at least one host-option field to update.'
				return
			}
			if (-not $PSCmdlet.ShouldProcess(
				"NFS host option $HostOptionId on export $ExportId",
				'Update')) {
				return
			}
			$Body = ConvertTo-Json -InputObject $BodyObject -Depth 4
			$Export = [uri]::EscapeDataString($ExportId)
			$Option = [uri]::EscapeDataString($HostOptionId)
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/exports/" +
				"$Export/nfs_host_options/$Option/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Patch'
				Body        = $Body
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Update NFS host option"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams
				if ($PassThru -and $SyncResult) {
					Write-Output $true
				}
			}
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Update NFS host option" `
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
