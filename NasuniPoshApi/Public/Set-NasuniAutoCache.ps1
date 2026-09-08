function Set-NasuniAutoCache {
	<#
	.SYNOPSIS
		Enables auto-caching for a folder on a Nasuni volume and Edge Appliance.

	.DESCRIPTION
		Configures auto-caching (metadata-only or metadata-and-data) for a
		specified path on a Nasuni volume, causing the Edge Appliance to
		proactively pull the folder contents into its local cache. Metadata
		auto-caching is useful during data migrations where faulting in
		metadata for a large number of files on demand may degrade
		performance. Data auto-caching retains data in cache so it is not
		considered for eviction.

		The operation starts an asynchronous job on the Edge Appliance;
		monitor progress via NMC alerts. Completing the operation may take
		days depending on bandwidth, latency, and the number of objects in
		the volume. Run this operation as far in advance as is practical.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted interactively, but
		supplying this parameter enables credential caching for unattended
		automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead of a plain-text
		value.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume. Find via
		Get-NasuniVolume or NMC File Browser URL.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find via
		Get-NasuniFiler.

	.PARAMETER FolderPath
		Path to the folder where auto-caching should be enabled. Defaults
		to "/" (entire volume). Backslashes are converted to forward slashes
		automatically. For data-and-metadata mode, specify a subfolder to
		avoid faulting in the entire volume.

	.PARAMETER Mode
		Whether to auto-cache metadata only or both metadata and data.
		Valid values: metadata, metadata_and_data. Defaults to metadata.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		re-fetches and returns the updated object.

	.EXAMPLE
		Set-NasuniAutoCache -Verbose -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Enable metadata auto-caching for the entire volume (default
		path "/") on the specified Edge Appliance.

	.EXAMPLE
		Set-NasuniAutoCache -Verbose -Mode metadata_and_data `
			-FolderPath "/Subfolder" -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Enable data-and-metadata auto-caching for "/Subfolder" on the
		specified volume and Edge Appliance.

	.OUTPUTS
		Nasuni.AutoCache
		The updated auto-cache object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case aliases (volume_guid, guid, filer_serial_number) match API property names for pipeline binding.

	.LINK
		Get-NasuniAutoCache

	.LINK
		Remove-NasuniAutoCache

	.LINK
		https://docs.nasuni.com
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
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
		[Alias('path')]
		[string]$FolderPath = "/",

		[Parameter(Position = 7, ValueFromPipelineByPropertyName = $true)]
		[ValidateSet("metadata", "metadata_and_data")]
		[string]$Mode = "metadata",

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
			$FolderPath = $FolderPath -replace ('\\', '/')

			if (-not $PSCmdlet.ShouldProcess(
				"$Mode auto-cache on volume $VolumeGuid, path $FolderPath",
				"Set")) {
				return
			}

			$BodyParameters = @{
				path = $FolderPath
				mode = $Mode
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/auto-cached-folders/"

			Write-Debug (
				"Auto-cache (Path: $FolderPath, Mode: $Mode, " +
				"FilerSerialNumber: $FilerSerialNumber, VolumeGuid: $VolumeGuid)..."
			)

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
					Action           = "Auto-cache '$FolderPath' update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 1027
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					Write-Verbose "Getting info on updated auto-cache..."
					$GetParams = @{
						UserName          = $UserName
						Password          = $Password
						NmcHostname       = $NmcHostname
						VolumeGuid        = $VolumeGuid
						FilerSerialNumber = $FilerSerialNumber
					}
					$Result = Get-NasuniAutoCache @GetParams |
						Where-Object { $_.path -eq $FolderPath }
					Write-Output $Result
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Set auto-cache" `
				-Context @{ vol = $VolumeGuid; path = $FolderPath } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
