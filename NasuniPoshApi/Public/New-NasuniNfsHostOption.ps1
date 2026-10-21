function New-NasuniNfsHostOption {
	<#
	.SYNOPSIS
		Adds an NFS host option to an export.

	.DESCRIPTION
		Creates a host option under an NFS export. Requires NMC
		21.2 or later. Defaults match a new export: every host,
		root_squash, sync, and sys. This does not change the
		export record itself.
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
		One or more of sys, krb5, krb5i, and krb5p.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		New-NasuniNfsHostOption -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial -ExportId $ExportId `
			-HostSpec '10.0.0.0/8' -Verify

		Adds a host option for that network and waits.

	.EXAMPLE
		Get-NasuniNfsExport -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial |
			ForEach-Object {
				New-NasuniNfsHostOption `
					-NmcHostname nmc.example.com -UserName admin `
					-VolumeGuid $_.volume_guid `
					-FilerSerialNumber $_.filer_serial_number `
					-ExportId $_.id -HostSpec '10.0.0.0/8' -Verify
			}

		Adds that host option on each export. The export id is
		passed explicitly because id is also the host-option field.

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

		# The API field is readonly. An alias of that name matches
		# this parameter and PowerShell 5.1 rejects every call.
		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$ReadOnly = $false,

		# No hostspec alias. It matches this parameter name, and
		# PowerShell 5.1 then rejects every call that sets it.
		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$HostSpec = '*',

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('access_mode')]
		[ValidateSet('root_squash', 'no_root_squash', 'all_squash')]
		[string]$AccessMode = 'root_squash',

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('perf_mode')]
		[ValidateSet('sync', 'async', 'no_wdelay')]
		[string]$PerfMode = 'sync',

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('sec_options')]
		[string[]]$SecOptions = @('sys'),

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
			$SecList = Resolve-SecOptions -InputObject $SecOptions `
				-Cmdlet $PSCmdlet -Required
			if (-not $PSCmdlet.ShouldProcess(
				"NFS host option on export $ExportId",
				'Create')) {
				return
			}
			$BodyObject = @{
				readonly    = [bool]$ReadOnly
				hostspec    = $HostSpec
				access_mode = $AccessMode
				perf_mode   = $PerfMode
				sec_options = @($SecList)
			}
			$Body = ConvertTo-Json -InputObject $BodyObject -Depth 4
			$Export = [uri]::EscapeDataString($ExportId)
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/exports/" +
				"$Export/nfs_host_options/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Post'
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
					Action           = "Create NFS host option"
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
				-Action "Create NFS host option" `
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
