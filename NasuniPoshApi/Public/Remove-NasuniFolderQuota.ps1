function Remove-NasuniFolderQuota {
	<#
	.SYNOPSIS
		Removes an existing folder quota from a Nasuni volume via
		the NMC API.

	.DESCRIPTION
		Deletes a folder quota identified by its numeric ID from
		the specified Nasuni volume. The quota is removed through
		the NMC REST API DELETE endpoint. Use Get-NasuniFolderQuota
		to discover quota IDs. This is a destructive operation; the
		quota enforcement will be permanently removed.

	.PARAMETER UserName
		NMC API user name. If omitted you will be prompted.
		Required for unattended execution so the password-caching
		system can store or retrieve credentials.

	.PARAMETER Password
		NMC API password in plain text. Prefer omitting this
		parameter and letting the password-caching system handle
		credentials securely via DPAPI.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console
		(NMC).

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER Id
		The numeric ID of the folder quota to remove. Retrieve via
		Get-NasuniFolderQuota.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Only applies when -Verify or -PassThru is specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		returns $true to the pipeline.

	.EXAMPLE
		Get-NasuniFolderQuota -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' |
			Where-Object path -EQ '/Data/Projects' |
			Remove-NasuniFolderQuota -NmcHostname nmc.example.com `
				-UserName admin

		Retrieves folder quotas for a volume, selects the one on
		/Data/Projects, and removes it.

	.EXAMPLE
		Remove-NasuniFolderQuota -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-Id 15

		Removes the folder quota with ID 15.

	.OUTPUTS
		None. When -PassThru is specified, returns [bool] $true
		after the NMC confirms the deletion completed.

	.NOTES
		Snake_case alias volume_guid matches the API property name for pipeline binding.

	.LINK
		Get-NasuniFolderQuota

	.LINK
		New-NasuniFolderQuota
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
		[string]$Id,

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
			if (-not $PSCmdlet.ShouldProcess(
				"Folder quota $Id on volume $VolumeGuid",
				"Remove")) {
				return
			}

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/folder-quotas/$Id/"

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Delete'
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Folder quota removal"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1026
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
				-Action "Remove folder quota" `
				-Context @{ id = $Id; vol = $VolumeGuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
