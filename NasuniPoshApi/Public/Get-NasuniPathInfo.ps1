function Get-NasuniPathInfo {
	<#
	.SYNOPSIS
		Retrieves folder path information and statistics from a Nasuni
		Management Console (NMC).

	.DESCRIPTION
		Retrieves detailed information and statistics for a specified folder
		path on a Nasuni volume via a two-step process:
		1. Triggers a statistics refresh for the specified path (POST)
		2. Retrieves the updated path information (GET)

		Includes intelligent retry logic that waits for the statistics
		refresh to complete, automatically adjusts wait times based on
		actual refresh duration, retries on 404 errors (path statistics
		not yet ready), uses exponential backoff, and times out after
		15 seconds if the refresh does not complete.

		Wait time between POST and GET is dynamically adjusted: decreases
		if refresh completes quickly, increases if retries are needed. The
		minimum is constrained by CONST_NmcGetThrottleMsec (default 200ms).

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted. Supply this
		parameter to enable DPAPI-backed credential caching for unattended
		automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead of a plain-text
		value.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER VolumeGuid
		GUID of the Nasuni volume containing the path. Find via
		Get-NasuniVolume, or in the NMC File Browser URL. Accepts
		pipeline input by property name.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find via
		Get-NasuniFiler or the NMC web interface. Accepts pipeline
		input by property name.

	.PARAMETER Path
		Folder path relative to the volume root. Default: "/" (root).
		Both forward slashes and backslashes are accepted; backslashes
		are converted to forward slashes for the API call.

	.EXAMPLE
		Get-NasuniPathInfo -NmcHostname nmc.example.com -UserName admin `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-Path "/Example"

		Retrieves folder info for "/Example" on the specified volume
		and NEA.

	.EXAMPLE
		$volume | Get-NasuniPathInfo -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-Path "/Data/Projects"

		Retrieves folder info using pipeline input for VolumeGuid.

	.OUTPUTS
		Nasuni.PathInfo
		Path information from the NMC API including path, size,
		file_count, folder_count, and other API-returned
		properties.

	.NOTES
		Uses $script:NasuniPathInfoRefreshWaitMsec to adaptively tune the
		wait between POST and GET, improving performance over repeated calls.
		Snake_case aliases (volume_guid, filer_serial_number) match API property names for pipeline binding.

	.LINK
		Get-NasuniVolumeReport

	.LINK
		Invoke-NasuniRestMethod
	#>
	[CmdletBinding()]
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
	   
		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Path = "/"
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
			$PathReplace = $Path -replace ('\\', '/')
			$PathEncoded = ConvertTo-EncodedPathSegments -Path $PathReplace
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/path$PathEncoded"

			Write-Verbose "Get path info: '$PathReplace' on volume '$VolumeGuid'..."
			Write-Debug (
				"Getting path info (Path: $PathReplace, " +
				"VolumeGuid: $VolumeGuid, " +
				"FilerSerialNumber: $FilerSerialNumber)..."
			)

			# Refresh stats on the supplied path
			Write-Debug "Refreshing stats for path..."
			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Post'
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			# Initialize the NasuniPathInfoRefreshWaitMsec if it is not set
			if ($null -eq $script:NasuniPathInfoRefreshWaitMsec) {
				$script:NasuniPathInfoRefreshWaitMsec = $script:ModuleConstants.NmcGetThrottleMsec
			}
			
			Write-Debug "Waiting $script:NasuniPathInfoRefreshWaitMsec msec for path statistics refresh..."
			$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

			# Sleep to allow the NMC to complete the path statistics refresh
			Start-Sleep -Milliseconds $script:NasuniPathInfoRefreshWaitMsec

			# Get the path info
			Write-Debug "Getting path info..."
			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Get'
				ErrorAction  = 'Stop'
			}
			
			$Response = $null
			$RetryAttempt = $true
			$RetryCount = 0
			
			while ($RetryAttempt) {
				try {
					if ($Stopwatch.Elapsed.TotalSeconds -gt 15) {
						$TotalMsec = $([math]::Round($Stopwatch.Elapsed.TotalMilliseconds, 0))

						# Wait between post and get should not need to be longer than 5 seconds
						$script:NasuniPathInfoRefreshWaitMsec = 5000
												
						throw "Timeout retrying path refresh after $TotalMsec msec"
					}

					$RetryCount++
					$Response = Invoke-NasuniRestMethod @RestParams
					$RetryAttempt = $false
					$TotalMsec = $([math]::Round($Stopwatch.Elapsed.TotalMilliseconds, 0))
					Write-Debug "Path refresh completed successfully in $TotalMsec msec"
					
					if ($RetryCount -gt 1) {
						$script:NasuniPathInfoRefreshWaitMsec =
							$TotalMsec + $script:ModuleConstants.NmcGetThrottleMsec
					} else {
						$script:NasuniPathInfoRefreshWaitMsec -=
							$script:ModuleConstants.NmcGetThrottleMsec
					}

					$MinWait = $script:ModuleConstants.NmcGetThrottleMsec
					if ($script:NasuniPathInfoRefreshWaitMsec -lt $MinWait) {
						$script:NasuniPathInfoRefreshWaitMsec = $MinWait
					}
				} catch {
					Write-Debug (
						"$($MyInvocation.MyCommand.Name): " +
						"Path refresh error: " +
						"$($_.Exception.Message)"
					)
					$ErrorMessage = $_.Exception.Message
					if ($ErrorMessage -match "\(404\)") {
						Write-Debug ("Received 404 error, retrying path refresh " +
							"(elapsed: $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2))s)...")
						Start-Sleep -Milliseconds 750
						continue
					} else {
						if ($ErrorMessage -match "Timeout") {
							Write-Debug "Timeout error, halting for 5 seconds..."
							Start-Sleep -Seconds 5
						}
						throw
					}
				}
			}
			
			$Response.PSObject.TypeNames.Insert(0, 'Nasuni.PathInfo')
			Write-Output $Response
			
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Get path info" `
				-Context @{ vol = $VolumeGuid; path = $PathReplace } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
