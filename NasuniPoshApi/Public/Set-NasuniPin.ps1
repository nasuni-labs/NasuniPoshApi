function Set-NasuniPin {
	<#
	.SYNOPSIS
		Configures metadata or data-and-metadata pinning for a Nasuni volume
		path on a specific Edge Appliance.

	.DESCRIPTION
		Pins metadata or data and metadata for a specified path on a Nasuni
		volume, causing objects not already in cache to be faulted in from the
		cloud. Metadata pinning is useful during data migrations where faulting
		in metadata for a large number of files on demand may degrade
		performance. Data pinning retains data in cache so it is not considered
		for eviction.

		The operation starts an asynchronous job on the Edge Appliance; monitor
		progress via NMC alerts. Completing the operation may take days
		depending on bandwidth, latency, and the number of objects in the
		volume. Run this operation as far in advance as is practical.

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

	.PARAMETER Path
		Path to the folder where pinning should start. Defaults to "/"
		(entire volume). Backslashes are converted to forward slashes
		automatically. For data-and-metadata mode, specify a subfolder to
		avoid faulting in the entire volume.

	.PARAMETER Mode
		Whether to pin metadata only or both metadata and data. Valid values:
		metadata, metadata_and_data. Defaults to metadata.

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
		Set-NasuniPin -Verbose -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Pin all metadata for the given volume and Edge Appliance
		(default path "/").

	.EXAMPLE
		Set-NasuniPin -Verbose -Mode metadata_and_data `
			-Path "/Subfolder" -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Pin data and metadata for "/Subfolder" on the given volume and
		Edge Appliance.

	.OUTPUTS
		Nasuni.Pin
		The updated pin object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case aliases (volume_guid, guid, filer_serial_number) match API property names for pipeline binding.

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
		[string]$Path = "/",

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
			$Path = $Path -replace ('\\', '/')

			if (-not $PSCmdlet.ShouldProcess(
				"$Mode pin on volume $VolumeGuid, path $Path",
				"Set")) {
				return
			}

			$BodyParameters = @{
				path = $Path
				mode = $Mode
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/pinned-folders/"

			Write-Debug (
				"Pin (Path: $Path, Mode: $Mode, " +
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
					Action           = "Pin '$Path' update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					Write-Verbose "Getting info on updated pin..."
					$GetParams = @{
						UserName          = $UserName
						Password          = $Password
						NmcHostname       = $NmcHostname
						VolumeGuid        = $VolumeGuid
						FilerSerialNumber = $FilerSerialNumber
					}
					$Result = Get-NasuniPin @GetParams |
						Where-Object { $_.path -eq $Path }
					Write-Output $Result
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Set pin" `
				-Context @{ vol = $VolumeGuid; path = $Path } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
