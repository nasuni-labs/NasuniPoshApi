function Set-NasuniVolumeFilerSetting {
	<#
	.SYNOPSIS
		Updates volume-NEA settings (including auditing) via the
		NMC API.

	.DESCRIPTION
		Sends a PATCH request to update auditing configuration for
		a specific volume-NEA pair. Only parameters that are
		explicitly supplied are included in the request body. The
		auditing sub-object is built only when at least one
		auditing parameter is bound.

		Pipe volume-NEA objects from Get-NasuniVolumeFilerSetting
		to populate VolumeGuid and FilerSerialNumber automatically.
		Use -PassThru to return the updated settings object for
		further pipeline processing.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted
		interactively, but supplying this parameter enables
		credential caching for unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead of a
		plain-text value.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER AuditingEnabled
		Enable or disable auditing on this volume-NEA pair.

	.PARAMETER EventsCreate
		Audit file/folder creation events.

	.PARAMETER EventsDelete
		Audit file/folder deletion events.

	.PARAMETER EventsRename
		Audit file/folder rename events.

	.PARAMETER EventsClose
		Audit file close events.

	.PARAMETER EventsSecurity
		Audit security/permission change events.

	.PARAMETER EventsMetadata
		Audit metadata change events.

	.PARAMETER EventsWrite
		Audit file write events.

	.PARAMETER EventsRead
		Audit file read events.

	.PARAMETER PruneAuditLogs
		Enable automatic pruning of audit logs.

	.PARAMETER DaysToKeep
		Number of days to keep audit logs when pruning is enabled.

	.PARAMETER SyslogExport
		Enable syslog export of audit events.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint and, once synced, re-fetches
		and returns the updated settings object.

	.EXAMPLE
		Set-NasuniVolumeFilerSetting `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-AuditingEnabled $true -EventsCreate $true `
			-EventsDelete $true -PassThru

		Enables auditing with create and delete events and returns
		the updated settings.

	.EXAMPLE
		Get-NasuniVolumeFilerSetting `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 |
			Set-NasuniVolumeFilerSetting `
				-NmcHostname nmc.example.com -UserName admin `
				-SyslogExport $true

		Enables syslog export on all Nasuni Edge Appliances
		(NEAs) for the specified volume.

	.EXAMPLE
		Set-NasuniVolumeFilerSetting `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-PruneAuditLogs $true -DaysToKeep 90

		Enables audit log pruning and keeps logs for 90 days.

	.OUTPUTS
		PSCustomObject
		The updated volume-NEA setting object when -PassThru is
		specified; otherwise no output.

	.NOTES
		Snake_case aliases are provided for backward
		compatibility: volume_guid, filer_serial_number.

	.LINK
		Get-NasuniVolumeFilerSetting

	.LINK
		Export-NasuniVolumeFilerSetting
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$AuditingEnabled,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsCreate,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsDelete,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsRename,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsClose,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsSecurity,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsMetadata,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsWrite,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$EventsRead,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$PruneAuditLogs,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[int]$DaysToKeep,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$SyslogExport,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru
	)

	begin {
		if (-not $UserName) {
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString -UserName $UserName
		}
	}

	process {
		try {
			$BodyParameters = @{}

			$AuditingParamNames = @(
				'AuditingEnabled', 'EventsCreate', 'EventsDelete',
				'EventsRename', 'EventsClose', 'EventsSecurity',
				'EventsMetadata', 'EventsWrite', 'EventsRead',
				'PruneAuditLogs', 'DaysToKeep', 'SyslogExport'
			)
			$HasAuditing = $false
			foreach ($Name in $AuditingParamNames) {
				if ($PSBoundParameters.ContainsKey($Name)) {
					$HasAuditing = $true
					break
				}
			}

			if ($HasAuditing) {
				$Auditing = @{}
				$Events = @{}
				$Logs = @{}

				if ($PSBoundParameters.ContainsKey('AuditingEnabled')) {
					$Auditing['enabled'] = $AuditingEnabled
				}

				$EventFields = @{
					EventsCreate   = 'create'
					EventsDelete   = 'delete'
					EventsRename   = 'rename'
					EventsClose    = 'close'
					EventsSecurity = 'security'
					EventsMetadata = 'metadata'
					EventsWrite    = 'write'
					EventsRead     = 'read'
				}
				foreach ($Param in $EventFields.GetEnumerator()) {
					if ($PSBoundParameters.ContainsKey($Param.Key)) {
						$Events[$Param.Value] =
							$PSBoundParameters[$Param.Key]
					}
				}
				if ($Events.Count -gt 0) {
					$Auditing['events'] = $Events
				}

				if ($PSBoundParameters.ContainsKey('PruneAuditLogs')) {
					$Logs['prune_audit_logs'] = $PruneAuditLogs
				}
				if ($PSBoundParameters.ContainsKey('DaysToKeep')) {
					$Logs['days_to_keep'] = $DaysToKeep
				}
				if ($Logs.Count -gt 0) {
					$Auditing['logs'] = $Logs
				}

				if ($PSBoundParameters.ContainsKey('SyslogExport')) {
					$Auditing['syslog_export'] = $SyslogExport
				}

				$BodyParameters['auditing'] = $Auditing
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters -Depth 4

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/"

			if (-not $PSCmdlet.ShouldProcess(
				"volume-NEA setting for volume $VolumeGuid, NEA $FilerSerialNumber",
				"Update")) {
				return
			}

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Patch'
				Body         = $Body
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Volume-filer setting update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 1024
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.VolumeFilerSetting')
						$FilerLookup = Get-FilerLookup `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						Write-Verbose "Getting updated volume-NEA settings..."
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							NmcHostname       = $NmcHostname
							VolumeGuid        = $VolumeGuid
							FilerSerialNumber = $FilerSerialNumber
						}
						$Setting = Get-NasuniVolumeFilerSetting @GetParams
						Write-Output $Setting
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: " +
				"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Set volume-NEA setting" `
				-Context @{
					vol   = $VolumeGuid
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
