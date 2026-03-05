function New-NasuniFolderQuota {
	<#
	.SYNOPSIS
		Creates a new folder quota on a Nasuni volume via the NMC API.

	.DESCRIPTION
		Creates a new folder quota for a specified volume using the Nasuni
		Management Console (NMC) API. Supports pipeline input for bulk operations
		and the -PassThru switch to return the newly created quota object. For bulk
		quota creation from CSV files, use Import-NasuniFolderQuota instead.

		Folder paths are normalized to use forward slashes before submission to
		the API.

	.PARAMETER UserName
		NMC API username. Defaults to cached credentials via Get-Password. Required
		for unattended automation to enable password caching.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and using -UserName with the
		password caching system, which secures passwords via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER FolderPath
		The path to a folder within the volume. Backslashes are automatically
		converted to forward slashes for the API.

	.PARAMETER QuotaLimit
		The quota limit in bytes. For example, 1099511627776 represents 1 TB.

	.PARAMETER Email
		Optional. An e-mail address to receive quota notifications.

	.PARAMETER Type
		The quota type. Defaults to "quota".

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
		re-fetches and returns the newly created folder quota object.

	.EXAMPLE
		New-NasuniFolderQuota -NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FolderPath '/Data/Projects' -QuotaLimit 1099511627776

		Creates a 1 TB folder quota for the /Data/Projects folder.

	.EXAMPLE
		New-NasuniFolderQuota -NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FolderPath '/Data/Shared' -QuotaLimit 549755813888 `
			-Email 'storage-admin@example.com' -PassThru

		Creates a 512 GB quota with e-mail notification and returns the new
		quota object.

	.OUTPUTS
		PSCustomObject. The new folder quota object when -PassThru is specified.

	.NOTES
		Snake_case aliases (volume_guid, path, limit, type) match API property names for pipeline binding.

	.LINK
		Import-NasuniFolderQuota

	.LINK
		Get-NasuniFolderQuota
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
		[Alias('path')]
		[string]$FolderPath,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[Alias('limit')]
		[long]$QuotaLimit,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Email,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet('rule', 'quota')]
		[string]$Type = "quota",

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
			$NormalizedPath = $FolderPath -replace '\\', '/'

			$BodyParameters = @{
				type  = $Type
				path  = $NormalizedPath
				limit = $QuotaLimit
			}

			if ($Email) {
				$BodyParameters["email"] = $Email
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/folder-quotas/"

			if (-not $PSCmdlet.ShouldProcess(
				"Folder quota on $NormalizedPath (limit $QuotaLimit bytes) on volume $VolumeGuid",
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
					Action           = "Folder quota '$NormalizedPath' creation"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if (-not $SyncResult) {
					Write-Warning (
						"Folder quota creation failed for " +
						"'$NormalizedPath'. Check the NMC " +
						"for details. One possible cause is " +
						"that the folder path does not exist " +
						"on the volume."
					)
				}

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.FolderQuota')
						$FilerLookup = Get-FilerLookup -NmcHostname $NmcHostname -UserName $UserName -Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						$GetParams = @{
							UserName    = $UserName
							Password    = $Password
							NmcHostname = $NmcHostname
							VolumeGuid  = $VolumeGuid
						}
						$AppliedUrl =
							$SyncResult.links.applied_resource.href
						if ($AppliedUrl) {
							$QuotaId =
								$AppliedUrl.TrimEnd('/').Split('/')[-1]
							$GetParams['Id'] = $QuotaId
							$NewQuota = Get-NasuniFolderQuota @GetParams
						} else {
							$NewQuota =
								Get-NasuniFolderQuota @GetParams |
								Where-Object {
									$_.path -eq $NormalizedPath
								}
						}
						Write-Output $NewQuota
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Create folder quota" `
				-Context @{ path = $FolderPath; vol = $VolumeGuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
