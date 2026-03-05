function Set-NasuniVolume {
	<#
	.SYNOPSIS
		Updates properties of an existing Nasuni volume via the
		NMC API.

	.DESCRIPTION
		Sends a PATCH request to update volume settings. The API
		supports two distinct update operations: setting the
		volume quota, or configuring remote access. Use the Quota
		parameter set for quota changes and the RemoteAccess
		parameter set for remote access configuration.

		Pipe volume objects from Get-NasuniVolume to populate the
		VolumeGuid parameter automatically. Use -PassThru to
		return the updated volume object.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted.
		Supply this parameter to enable password caching for
		unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER Quota
		Maximum volume capacity in gigabytes. Set to 0 for
		unlimited. Quotas are applied after each successful
		snapshot.

	.PARAMETER RemoteAccessEnabled
		Whether remote access is enabled for the volume.

	.PARAMETER AccessPermissions
		Remote access permission applied to all other Nasuni Edge
		Appliances (NEAs) on the account. Valid values: 'readonly',
		'readwrite', 'custom'. Use 'custom' with FilerAccess to
		set per-NEA permissions.

	.PARAMETER FilerAccess
		Array of hashtables specifying per-NEA access when
		AccessPermissions is 'custom'. Each hashtable requires
		'filer_guid' and 'permission' keys. Valid permission
		values: 'disabled', 'readonly', 'readwrite'.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation
		completed (synced), then returns the updated volume
		object.

	.EXAMPLE
		Get-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin | Where-Object Name -EQ "Data" |
			Set-NasuniVolume -NmcHostname nmc.example.com `
				-UserName admin -Quota 500

		Sets a 500 GB quota on the "Data" volume.

	.EXAMPLE
		Set-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-Quota 0

		Removes the quota (unlimited) on the specified volume.

	.EXAMPLE
		Set-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-RemoteAccessEnabled $true `
			-AccessPermissions 'readonly' -PassThru

		Enables read-only remote access and returns the updated
		volume object.

	.OUTPUTS
		PSCustomObject
		The updated volume object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case alias volume_guid is supported for backward
		compatibility.

	.LINK
		Get-NasuniVolume

	.LINK
		New-NasuniVolume
	#>
	[CmdletBinding(DefaultParameterSetName = 'Quota',
		SupportsShouldProcess = $true)]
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

		[Parameter(ParameterSetName = 'Quota', Mandatory = $true)]
		[ValidateRange(0, [int]::MaxValue)]
		[int]$Quota,

		[Parameter(ParameterSetName = 'RemoteAccess',
			Mandatory = $true)]
		[Alias('remote_access_enabled')]
		[bool]$RemoteAccessEnabled,

		[Parameter(ParameterSetName = 'RemoteAccess',
			Mandatory = $true)]
		[ValidateSet('readonly', 'readwrite', 'custom')]
		[Alias('access_permissions')]
		[string]$AccessPermissions,

		[Parameter(ParameterSetName = 'RemoteAccess')]
		[Alias('filer_access')]
		[hashtable[]]$FilerAccess,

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
			switch ($PSCmdlet.ParameterSetName) {
				'Quota' {
					$BodyParameters = @{
						quota = $Quota
					}
				}

				'RemoteAccess' {
					$RemoteAccess = @{
						enabled            = $RemoteAccessEnabled
						access_permissions = $AccessPermissions
					}

					if ($FilerAccess) {
						$RemoteAccess['filer_access'] = $FilerAccess
					} else {
						$RemoteAccess['filer_access'] = @()
					}

					$BodyParameters = @{
						remote_access = $RemoteAccess
					}
				}
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters `
				-Depth 4

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)" +
				"/volumes/$VolumeGuid/"

			if (-not $PSCmdlet.ShouldProcess(
				"volume $VolumeGuid", "Update")) {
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
					Action           = "Volume '$VolumeGuid' update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 824
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.Volume')
						$FilerLookup = Get-FilerLookup `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						Write-Verbose (
							"Getting info on updated volume..."
						)
						$GetParams = @{
							UserName     = $UserName
							Password     = $Password
							NmcHostname  = $NmcHostname
							VolumeGuid   = $VolumeGuid
						}
						$Volume = Get-NasuniVolume @GetParams
						Write-Output $Volume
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
				-Action "Set volume" `
				-Context @{ vol = $VolumeGuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
