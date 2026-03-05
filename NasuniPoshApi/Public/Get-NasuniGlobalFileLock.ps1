function Get-NasuniGlobalFileLock {
	<#
	.SYNOPSIS
		Retrieves Global File Lock (GFL) status for a folder path
		on a Nasuni volume.

	.DESCRIPTION
		Queries the NMC API path info endpoint to retrieve the
		Global File Lock configuration for a specific folder path.
		Uses a two-step process: triggers a statistics refresh
		(POST) and then retrieves the updated path information
		(GET). Returns a focused PSCustomObject containing only
		GFL-related properties, enriched with FilerDescription
		(unless -Raw is specified).

		When -Raw is specified, returns the full
		Get-NasuniPathInfo response instead of the projected
		GFL object.

		Accepts pipeline input for bulk lookups across multiple
		volumes or paths.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted. Supply
		this parameter to enable password caching for unattended
		automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and
		letting the password caching system handle credentials
		securely via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER VolumeGuid
		The GUID of the Nasuni volume containing the path.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER FolderPath
		Folder path relative to the volume root. Both forward
		slashes and backslashes are accepted; backslashes are
		converted to forward slashes for the API call.

	.PARAMETER Raw
		When specified, returns the full Get-NasuniPathInfo
		response instead of the projected GFL custom object.
		Skips FilerDescription enrichment.

	.PARAMETER NoCache
		When specified, bypasses the filer lookup cache and
		fetches fresh NEA data from the API. Ignored when -Raw
		is also specified (no cache is used).

	.EXAMPLE
		Get-NasuniGlobalFileLock -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-FolderPath '/Data'

		Retrieves GFL status for the /Data folder.

	.EXAMPLE
		$paths | Get-NasuniGlobalFileLock `
			-NmcHostname nmc.example.com -UserName admin

		Retrieves GFL status for multiple paths via pipeline
		input.

	.OUTPUTS
		Nasuni.GlobalFileLock
		Object with VolumeGuid, FilerSerialNumber,
		FilerDescription, Path, GlobalLockingEnabled,
		GlobalLockingMode, and GlobalLockingInherited
		properties. When -Raw is specified, returns the full
		Nasuni.PathInfo object instead.

	.NOTES
		Snake_case aliases volume_guid, filer_serial_number, and
		path are supported for pipeline compatibility.

	.LINK
		Set-NasuniGlobalFileLock

	.LINK
		Remove-NasuniGlobalFileLock

	.LINK
		Export-NasuniGlobalFileLock

	.LINK
		Get-NasuniPathInfo
	#>
	[CmdletBinding()]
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
		[Alias('path')]
		[string]$FolderPath,

		[switch]$Raw,

		[switch]$NoCache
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
			$PathReplace = $FolderPath -replace ('\\', '/')

			Write-Verbose (
				"Getting GFL status for '$PathReplace' " +
				"on volume '$VolumeGuid'..."
			)

			$GetParams = @{
				UserName          = $UserName
				Password          = $Password
				NmcHostname       = $NmcHostname
				VolumeGuid        = $VolumeGuid
				FilerSerialNumber = $FilerSerialNumber
				Path              = $PathReplace
				ErrorAction       = 'Stop'
			}
			$PathInfo = Get-NasuniPathInfo @GetParams

			if ($Raw) {
				Write-Output $PathInfo
			} else {
				$LookupParams = @{
					NmcHostname = $NmcHostname
					UserName    = $UserName
					Password    = $Password
				}
				if ($NoCache) { $LookupParams['MaxCacheAgeSeconds'] = 0 }
				$FilerLookup = Get-FilerLookup @LookupParams
				$FilerInfo = $FilerLookup[$FilerSerialNumber]

				[PSCustomObject]@{
					PSTypeName            = 'Nasuni.GlobalFileLock'
					VolumeGuid            = $VolumeGuid
					FilerSerialNumber     = $FilerSerialNumber
					FilerDescription      = $FilerInfo.description
					Path                  = $PathReplace
					GlobalLockingEnabled  = $PathInfo.global_locking_enabled
					GlobalLockingMode     = $PathInfo.global_locking_mode
					GlobalLockingInherited =
						$PathInfo.global_locking_inherited
				} | Write-Output
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: " +
				"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Get Global File Lock" `
				-Context @{
					vol  = $VolumeGuid
					path = $FolderPath
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
