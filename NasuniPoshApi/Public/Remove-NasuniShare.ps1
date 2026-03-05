function Remove-NasuniShare {
	<#
	.SYNOPSIS
		Removes an existing share from a Nasuni volume via the
		NMC API.

	.DESCRIPTION
		Deletes a share identified by its numeric ID from the
		specified Nasuni volume and Edge Appliance. The share is
		removed through the NMC REST API DELETE endpoint.
		Use Get-NasuniShare to discover share IDs.
		This is a destructive operation; the share will be
		permanently removed and clients will lose access
		immediately.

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
		The GUID of the target Nasuni volume. Find via
		Get-NasuniVolume or NMC File Browser URL.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find
		via Get-NasuniFiler.

	.PARAMETER Id
		The numeric ID of the share to remove. Retrieve via
		Get-NasuniShare. This value is not visible in the NMC
		web interface.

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
		Get-NasuniShare -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 |
			Where-Object Name -EQ "Root$" |
			Remove-NasuniShare -Verbose `
				-NmcHostname nmc.example.com -UserName admin

		Retrieves shares for a volume, selects "Root$", and
		pipes it to Remove-NasuniShare to remove the share.

	.EXAMPLE
		Remove-NasuniShare -Verbose -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-Id 42

		Removes the share with ID 42 from the specified volume
		and Edge Appliance.

	.OUTPUTS
		None. When -PassThru is specified, returns [bool] $true
		after the NMC confirms the deletion completed.

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number match API property names for pipeline binding.

	.LINK
		Get-NasuniShare

	.LINK
		Get-NasuniVolume

	.LINK
		Get-NasuniFiler

	.LINK
		New-NasuniShare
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

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[int]$Id,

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
				"share $Id on volume $VolumeGuid",
				"Remove")) {
				return
			}

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/shares/$Id/"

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
					Action           = "Share removal"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 2825
					MaxBaseIntervalMs = 2000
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
				-Action "Remove share" `
				-Context @{ id = $Id } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
