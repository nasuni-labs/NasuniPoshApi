function Remove-NasuniAutoCache {
	<#
	.SYNOPSIS
		Disables auto-caching for a folder on a Nasuni volume and Edge
		Appliance.

	.DESCRIPTION
		Removes an existing auto-cache entry (metadata-only or
		data-and-metadata) for a specified path on a Nasuni volume and
		Edge Appliance. Use this cmdlet when auto-cached data is no longer
		needed locally and the auto-cache entry should be released.
		Requires a valid NMC hostname and credentials with permission to
		manage auto-cache. This is a destructive operation; auto-cached
		data may be evicted from the local cache after the entry is
		removed.

	.PARAMETER UserName
		NMC API user name. If omitted you will be prompted. Required for
		unattended execution so the password-caching system can store or
		retrieve credentials.

	.PARAMETER Password
		NMC API password in plain text. Prefer omitting this parameter and
		letting the password-caching system handle credentials securely via
		DPAPI.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console (NMC).

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume. Find via
		Get-NasuniVolume or NMC File Browser URL.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find via
		Get-NasuniFiler.

	.PARAMETER Path
		Folder path where the auto-cache starts. Defaults to "/" (entire
		volume). Both forward slashes and backslashes are accepted;
		backslashes are converted to forward slashes automatically.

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
		Remove-NasuniAutoCache -Verbose -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Removes the auto-cache entry for the entire volume on the specified
		Edge Appliance.

	.EXAMPLE
		Remove-NasuniAutoCache -Verbose `
			-Path "/Subfolder" -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Removes the auto-cache entry for "/Subfolder" on the specified
		volume and Edge Appliance.

	.OUTPUTS
		PSCustomObject. The API response describing the result.

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number match API property names for pipeline binding.

	.LINK
		Get-NasuniAutoCache

	.LINK
		Set-NasuniAutoCache

	.LINK
		Get-NasuniVolume

	.LINK
		Get-NasuniFiler
	#>
	[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Position = 4, Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Position = 5, Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Position = 6, ValueFromPipelineByPropertyName = $true)]
		[string]$Path = "/",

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
			$Path = $Path -replace ('\\', '/')
			$PathEncoded = ConvertTo-EncodedPathSegments -Path $Path

			if (-not $PSCmdlet.ShouldProcess(
				"auto-cache on volume $VolumeGuid, path $Path",
				"Remove")) {
				return
			}

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/auto-cached-folder$($PathEncoded)"

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Delete'
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			Write-Debug ("'$($Response.Message.Description)' " +
				"request status: $($Response.Message.Status)")

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Auto-cache removal"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1047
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
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Remove auto-cache" `
				-Context @{ vol = $VolumeGuid; path = $Path } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
