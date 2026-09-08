function Set-NasuniNfsExport {
	<#
	.SYNOPSIS
		Updates properties of an existing Nasuni NFS export via
		the NMC API.

	.DESCRIPTION
		Sends a PATCH request to update any combination of NFS
		export settings including comment, read-only status,
		allowed hosts, access mode, performance mode, and security
		options. Only parameters that are explicitly supplied are
		included in the request body.

		Pipe export objects from Get-NasuniNfsExport to populate the
		VolumeGuid, FilerSerialNumber, and Id parameters
		automatically. Use -PassThru to return the updated export
		object for further pipeline processing.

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

	.PARAMETER Id
		The numeric ID of the target NFS export.

	.PARAMETER Comment
		Comment to associate with the export.

	.PARAMETER ReadOnly
		When $true, the export is read-only.

	.PARAMETER HostSpec
		Allowed hosts for the export (comma-separated).

	.PARAMETER AccessMode
		NFS access mode. Valid values: root_squash,
		no_root_squash, all_squash.

	.PARAMETER PerfMode
		NFS performance mode. Valid values: sync, async,
		no_wdelay. Only "sync" is allowed for NFS Ganesha-backed
		volumes.

	.PARAMETER SecOptions
		Security options. Valid values: sys, krb5, krb5i, krb5p.
		Multiple values may be semicolon-separated (as written by
		Export-NasuniNfsExport) or passed as a string array. Only
		"sys" is supported with AD-joined Edges.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint and, once synced, re-fetches
		and returns the updated export object.

	.EXAMPLE
		Get-NasuniNfsExport -NmcHostname nmc.example.com `
			-UserName admin | Where-Object Name -EQ "Data" |
			Set-NasuniNfsExport -NmcHostname nmc.example.com `
				-UserName admin -AccessMode no_root_squash

		Changes the access mode on the "Data" NFS export.

	.EXAMPLE
		Set-NasuniNfsExport -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-Id 42 -ReadOnly $true -PassThru

		Makes export ID 42 read-only and returns the updated
		export object.

	.OUTPUTS
		PSCustomObject
		The updated export object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case aliases are provided for backward
		compatibility: volume_guid, filer_serial_number,
		access_mode, perf_mode, sec_options.

	.LINK
		Get-NasuniNfsExport

	.LINK
		New-NasuniNfsExport

	.LINK
		Remove-NasuniNfsExport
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

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[int]$Id,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Comment,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$ReadOnly,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$HostSpec,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet('root_squash', 'no_root_squash', 'all_squash')]
		[Alias('access_mode')]
		[string]$AccessMode,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet('sync', 'async', 'no_wdelay')]
		[Alias('perf_mode')]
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
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString -UserName $UserName
		}
	}

	process {
		try {
			$BodyParameters = @{}

			$FieldMap = @{
				Comment    = 'comment'
				ReadOnly   = 'readonly'
				HostSpec   = 'hostspec'
				AccessMode = 'access_mode'
				PerfMode   = 'perf_mode'
			}

			foreach ($Param in $FieldMap.GetEnumerator()) {
				if ($PSBoundParameters.ContainsKey($Param.Key)) {
					$Val = $PSBoundParameters[$Param.Key]
					if (Test-ClearSentinel $Val) {
						$Val = ''
					}
					$BodyParameters[$Param.Value] = $Val
				}
			}

			if ($PSBoundParameters.ContainsKey('SecOptions')) {
				$SecList = Resolve-SecOptions -InputObject $SecOptions `
					-Cmdlet $PSCmdlet
				if ($null -ne $SecList) {
					$BodyParameters['sec_options'] = @($SecList)
				}
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/exports/$Id/"

			if (-not $PSCmdlet.ShouldProcess(
				"NFS export $Id on volume $VolumeGuid",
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
					Action           = "NFS export update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs    = 2828
					MaxBaseIntervalMs = 2000
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.NfsExport')
						$FilerLookup = Get-FilerLookup `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						Write-Verbose "Getting info on updated export..."
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							VolumeGuid        = $VolumeGuid
							NmcHostname       = $NmcHostname
							Id                = $Id
						}
						$Export = Get-NasuniNfsExport @GetParams
						Write-Output $Export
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
				-Action "Set NFS export" `
				-Context @{ id = $Id } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
