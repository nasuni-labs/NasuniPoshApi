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
		15 seconds if the refresh does not complete. That cap does
		not add another 5-second wait. A web-request timeout still
		waits 5 seconds. A refresh whose message status is failure
		stops immediately and includes the API error description and
		the elapsed milliseconds. When the 15-second cap is reached, the
		function reads that same stat message once more and includes
		its status, code, and error description in the timeout error.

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
			# Time from the POST so an immediate failure still
			# reports elapsed milliseconds. The 15-second cap
			# below uses its own stopwatch, which starts after
			# this POST returns.
			$RefreshStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
			$Response = Invoke-NasuniRestMethod @RestParams

			$RefreshStatus = $null
			$RefreshDescription = $null
			$RefreshCode = $null
			$RefreshId = $null
			$RefreshMessageUrl = $null
			if ($Response -and
				$Response.PSObject.Properties['message'] -and
				$Response.message) {
				$RefreshMessage = $Response.message
				if ($RefreshMessage.PSObject.Properties['status']) {
					$RefreshStatus = [string]$RefreshMessage.status
				}
				if ($RefreshMessage.PSObject.Properties['code']) {
					$RefreshCode = [string]$RefreshMessage.code
				}
				if ($RefreshMessage.PSObject.Properties['id']) {
					$RefreshId = [string]$RefreshMessage.id
				}
				if ($RefreshMessage.PSObject.Properties['error'] -and
					$RefreshMessage.error -and
					$RefreshMessage.error.PSObject.Properties['description']) {
					$RefreshDescription =
						[string]$RefreshMessage.error.description
				}
				if ($RefreshMessage.PSObject.Properties['links'] -and
					$RefreshMessage.links -and
					$RefreshMessage.links.PSObject.Properties['self'] -and
					$RefreshMessage.links.self -and
					$RefreshMessage.links.self.PSObject.Properties['href']) {
					$RefreshMessageUrl = [string]$RefreshMessage.links.self.href
				}
			}

			Write-Debug (
				"Path refresh message accepted: status=$RefreshStatus " +
				"code=$RefreshCode id=$RefreshId"
			)

			if ($RefreshStatus -eq 'failure') {
				$TotalMsec = $([math]::Round(
					$RefreshStopwatch.Elapsed.TotalMilliseconds, 0))
				$FailureDetail = "status=$RefreshStatus code=$RefreshCode id=$RefreshId"
				if ($RefreshDescription) {
					$FailureDetail = "$RefreshDescription ($FailureDetail)"
				}
				throw (
					"Path refresh failed for path '$Path' on " +
					"volume GUID '$VolumeGuid' after $TotalMsec msec: " +
					"$FailureDetail"
				)
			}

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
			$CapMessage = $null
			
			while ($RetryAttempt) {
				try {
					if ($Stopwatch.Elapsed.TotalSeconds -gt 15) {
						$TotalMsec = $([math]::Round($Stopwatch.Elapsed.TotalMilliseconds, 0))

						# Wait between post and get should not need to be longer than 5 seconds
						$script:NasuniPathInfoRefreshWaitMsec = 5000

						# Read the same stat message. A new POST would
						# start a different stat and hide this result.
						# Follow the link the NMC returned. Rebuilding
						# it, or requiring its host to match the caller
						# host, treats an IP and a hostname as different
						# appliances and drops this stat detail. The NMC
						# already holds the credential from sign-in.
						$StatDetail = (
							"Accepted status=$RefreshStatus " +
							"code=$RefreshCode id=$RefreshId."
						)
						if ($RefreshMessageUrl) {
							try {
								$MessageParams = @{
									Hostname    = $NmcHostname
									UserName    = $UserName
									Password    = $Password
									Uri         = $RefreshMessageUrl
									Method      = 'Get'
									ErrorAction = 'Stop'
								}
								$FinalMessage = Invoke-NasuniRestMethod @MessageParams
								if ($FinalMessage -and
									$FinalMessage.PSObject.Properties['message'] -and
									$FinalMessage.message) {
									$FinalMessage = $FinalMessage.message
								}
								$FinalStatus = $null
								$FinalCode = $null
								$FinalDescription = $null
								if ($FinalMessage -and
									$FinalMessage.PSObject.Properties['status']) {
									$FinalStatus = [string]$FinalMessage.status
								}
								if ($FinalMessage -and
									$FinalMessage.PSObject.Properties['code']) {
									$FinalCode = [string]$FinalMessage.code
								}
								if ($FinalMessage -and
									$FinalMessage.PSObject.Properties['error'] -and
									$FinalMessage.error -and
									$FinalMessage.error.PSObject.Properties['description']) {
									$FinalDescription =
										[string]$FinalMessage.error.description
								}
								$StatDetail = (
									"Stat message status=$FinalStatus " +
									"code=$FinalCode id=$RefreshId " +
									"description=$FinalDescription."
								)
							} catch {
								$StatDetail = (
									"Stat message follow-up failed: " +
									"$($_.Exception.Message). " +
									"Accepted status=$RefreshStatus " +
									"code=$RefreshCode id=$RefreshId."
								)
							}
						} else {
							$StatDetail = (
								"Stat message was not read again: the " +
								"refresh response had no message URL. " +
								$StatDetail
							)
						}
						Write-Debug "Path refresh message after timeout: $StatDetail"

						# Leave the retry catch. That catch sleeps 5
						# seconds for a web-request timeout, and this
						# sentence also contains Timeout.
						$CapMessage = (
							"Timeout retrying path refresh for path " +
							"'$Path' on volume GUID '$VolumeGuid' " +
							"after $TotalMsec msec. $StatDetail"
						)
						break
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

			if ($CapMessage) {
				throw $CapMessage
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
