function Remove-NasuniNfsHostOption {
	<#
	.SYNOPSIS
		Removes one NFS host option from an export.

	.DESCRIPTION
		Deletes one host option. Requires NMC 21.2 or later.
		The export itself remains.
	.PARAMETER VolumeGuid
		Volume that owns the export.

	.PARAMETER FilerSerialNumber
		Edge Appliance that owns the export.

	.PARAMETER ExportId
		NFS export that owns the host option.

	.PARAMETER HostOptionId
		Host option to remove.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		Remove-NasuniNfsHostOption -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial -ExportId $ExportId `
			-HostOptionId $OptionId -Confirm:$false -Verify

		Removes the host option and waits for the appliance.

	.EXAMPLE
		Get-NasuniNfsHostOption -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial -ExportId $ExportId |
			ForEach-Object {
				Remove-NasuniNfsHostOption `
					-NmcHostname nmc.example.com -UserName admin `
					-VolumeGuid $VolumeGuid `
					-FilerSerialNumber $Serial `
					-ExportId $ExportId -HostOptionId $_.id `
					-Confirm:$false -Verify
			}

		Removes each host option on that export. The option id
		is passed explicitly.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniNfsHostOption
	#>
	[CmdletBinding(SupportsShouldProcess = $true,
		ConfirmImpact = 'High')]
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
			if (-not $PSCmdlet.ShouldProcess(
				"NFS host option $HostOptionId on export $ExportId",
				'Remove')) {
				return
			}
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
				Method      = 'Delete'
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Remove NFS host option"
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
				-Action "Remove NFS host option" `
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
