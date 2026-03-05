function Start-NasuniCacheJob {
	<#
	.SYNOPSIS
		Starts a cache job to bring metadata or data and metadata into the
		local cache on a Nasuni Edge Appliance.

	.DESCRIPTION
		Submits an asynchronous cache job for a specified path on a Nasuni
		volume, instructing the Edge Appliance to fault objects into its local
		cache from the cloud. Use metadata-only mode for broad pre-population
		(e.g. before a data migration) or metadata-and-data mode for targeted
		paths where data should be immediately available.

		Monitor progress via NMC alerts. Completing the operation may take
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

	.PARAMETER Path
		Path to the folder where the cache job should start. Defaults to "/"
		(entire volume). Backslashes are converted to forward slashes
		automatically. For metadata-and-data mode, specify a subfolder to
		avoid faulting in the entire volume.

	.PARAMETER Mode
		Whether to cache metadata only or both metadata and data. Valid
		values: metadata, metadata_and_data. Defaults to metadata.

	.EXAMPLE
		Start-NasuniCacheJob -Verbose -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Start a metadata cache job for the given volume and Edge Appliance
		(default path "/").

	.EXAMPLE
		Start-NasuniCacheJob -Verbose -Mode metadata_and_data `
			-Path "/Subfolder" -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80

		Start a data and metadata cache job for "/Subfolder" on the given
		volume and Edge Appliance.

	.OUTPUTS
		PSCustomObject. The API response from the NMC including job status.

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
		[string]$Mode = "metadata"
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
				"$Mode cache job on volume $VolumeGuid, path $Path",
				"Start")) {
				return
			}

			[bool]$MetadataOnly = $false

			if ($Mode -eq "metadata") {
				$MetadataOnly = $true
			}

			$BodyParameters = @{
				metadata_only = $MetadataOnly
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/cache-path$($PathEncoded)"

			Write-Verbose (
				"Start $Mode cache job for NEA '$FilerSerialNumber', " +
				"volume '$VolumeGuid', path '$Path'..."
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

			Write-Debug (
				"'$($Response.Message.Description)' request status: " +
				"$($Response.Message.Status)"
			)
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Cache $Mode" `
				-Context @{ vol = $VolumeGuid; path = $Path } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
