function New-NasuniNfsExport {
	<#
	.SYNOPSIS
		Creates a new NFS export on a Nasuni Edge Appliance via the NMC API.

	.DESCRIPTION
		Creates a new NFS export for a specified volume and Edge Appliance using the
		Nasuni Management Console (NMC) API. Supports pipeline input for bulk operations
		and the -PassThru switch to return the newly created export object. For bulk
		export creation from CSV files, use Import-NasuniNfsExport instead, which handles
		boolean string conversion automatically.

	.PARAMETER UserName
		NMC API username. Defaults to cached credentials via Get-Password. Required for
		unattended automation to enable password caching.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and using -UserName with the
		password caching system, which secures passwords via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER Name
		The name of the NFS export.

	.PARAMETER Path
		The path to a folder within the volume. Defaults to "/".

	.PARAMETER Comment
		An optional comment to associate with the export.

	.PARAMETER ReadOnly
		Make the export read-only.

	.PARAMETER HostSpec
		Allowed hosts for the export (comma-separated). Defaults to "*" (all hosts).

	.PARAMETER AccessMode
		NFS access mode. Valid values: root_squash (default), no_root_squash,
		all_squash.

	.PARAMETER PerfMode
		NFS performance mode. Valid values: sync (default), async, no_wdelay.
		Only "sync" is allowed for NFS Ganesha-backed volumes (NTFS Multiprotocol
		or NFS on Edges using Ganesha).

	.PARAMETER SecOptions
		Security options. Valid values: sys (default), krb5, krb5i,
		krb5p. Multiple values may be semicolon-separated (as written
		by Export-NasuniNfsExport) or passed as a string array. Create
		requires one or more protocols; #CLEAR is not valid on create.
		Only "sys" is supported with AD-joined Edges.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced or
		failed. Without this switch, the function returns as soon as the NMC
		accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Increase for operations that may take longer.
		Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		re-fetches and returns the newly created export object.

	.PARAMETER NoTestForExisting
		Skips the pre-creation check for an existing export, improving performance.

	.EXAMPLE
		New-NasuniNfsExport -NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Name 'Data' -Path '/Data'

		Creates an NFS export named 'Data' for the /Data folder.

	.EXAMPLE
		New-NasuniNfsExport -NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Name 'Shared' -Path '/' `
			-AccessMode no_root_squash -PerfMode async -PassThru

		Creates an export with custom access and performance modes and
		returns the new export object.

	.OUTPUTS
		PSCustomObject. The new export object when -PassThru is specified.

	.NOTES
		Snake_case parameter aliases are provided for pipeline compatibility:
		volume_guid, filer_serial_number, access_mode, perf_mode,
		sec_options.

	.LINK
		Import-NasuniNfsExport

	.LINK
		Get-NasuniNfsExport
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[string]$Name,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Path = "/",

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Comment,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[switch]$ReadOnly,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$HostSpec = "*",

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet('root_squash', 'no_root_squash', 'all_squash')]
		[Alias('access_mode')]
		[string]$AccessMode = "root_squash",

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet('sync', 'async', 'no_wdelay')]
		[Alias('perf_mode')]
		[string]$PerfMode = "sync",

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('sec_options')]
		[string[]]$SecOptions = @('sys'),

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru,

		[switch]$NoTestForExisting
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
			if (-not $NoTestForExisting) {
				$GetParams = @{
					UserName          = $UserName
					Password          = $Password
					NmcHostname       = $NmcHostname
					VolumeGuid        = $VolumeGuid
					FilerSerialNumber = $FilerSerialNumber
				}

				$ExistingExport = Get-NasuniNfsExport @GetParams |
					Where-Object { $_.Name -eq $Name }
				if ($ExistingExport) {
					Write-Warning (
						"Creating an NFS export ('$Name','$Path'):" +
						" Export already exists on NEA" +
						" '$FilerSerialNumber'."
					)
					if ($PassThru) {
						Write-Output $ExistingExport
					}
					return
				}
			}

			$SecList = Resolve-SecOptions -InputObject $SecOptions `
				-Cmdlet $PSCmdlet -Required

			$BodyParameters = @{
				name        = $Name
				path        = $Path
				readonly    = [bool]$ReadOnly
				hostspec    = $HostSpec
				access_mode = $AccessMode
				perf_mode   = $PerfMode
				sec_options = @($SecList)
			}

			if ($Comment) {
				$BodyParameters["comment"] = $Comment
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/exports/"

			if (-not $PSCmdlet.ShouldProcess(
				"NFS export $Name at $Path on NEA $FilerSerialNumber",
				"Create")) {
				return
			}

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Post'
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
					Action           = "NFS export '$Name' creation"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs    = 2822
					MaxBaseIntervalMs = 2000
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.NfsExport')
						$FilerLookup = Get-FilerLookup -NmcHostname $NmcHostname -UserName $UserName -Password $Password
						$FilerInfo = $FilerLookup[$Resource.Filer_Serial_Number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							NmcHostname       = $NmcHostname
							VolumeGuid        = $VolumeGuid
							FilerSerialNumber = $FilerSerialNumber
						}
						$AppliedUrl =
							$SyncResult.links.applied_resource.href
						$ParsedId = 0
						if ($AppliedUrl -and
							[int]::TryParse(
								$AppliedUrl.TrimEnd('/').Split('/')[-1],
								[ref]$ParsedId)) {
							$GetParams['Id'] = $ParsedId
							$NewExport = Get-NasuniNfsExport @GetParams
						} else {
							$NewExport = Get-NasuniNfsExport @GetParams |
								Where-Object { $_.Name -eq $Name -and
									$_.Filer_Serial_Number -eq
									$FilerSerialNumber }
						}
						Write-Output $NewExport
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): An error has occurred:" +
				" $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Create NFS export" `
				-Context @{export = $Name; path = $Path} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
