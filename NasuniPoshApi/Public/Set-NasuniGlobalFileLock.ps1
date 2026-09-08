function Set-NasuniGlobalFileLock {
	<#
	.SYNOPSIS
		Enables or changes Global File Lock (GFL) mode on a folder
		path via the NMC API.

	.DESCRIPTION
		Sends a POST request to enable Global File Lock on the
		specified folder path with the chosen locking mode. If GFL
		is already enabled, this changes the mode. The request is
		non-blocking; the NMC returns 202 Accepted and the Nasuni Edge Appliance (NEA)
		processes the change asynchronously.

		Pipe objects with volume_guid, path, and mode properties
		for bulk operations. Use Import-NasuniGlobalFileLock for
		CSV-driven bulk enablement.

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
		The GUID of the target Nasuni volume.

	.PARAMETER FolderPath
		Folder path relative to the volume root. Use forward
		slashes (e.g. "/Data/Projects").

	.PARAMETER Mode
		The Global File Lock mode. Valid values: optimized,
		advanced, asynchronous.

	.PARAMETER NoVerify
		Skips polling the NMC message endpoint for confirmation. By default,
		all changes are verified by polling until synced or failure. Use
		this switch when speed is preferred over per-item confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 30. Increase for operations that may take longer.
		Ignored when -NoVerify is specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		re-fetches and returns the updated object.

	.EXAMPLE
		Set-NasuniGlobalFileLock -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FolderPath '/Data' -Mode optimized

		Enables optimized GFL on the /Data folder.

	.EXAMPLE
		$gflSettings | Set-NasuniGlobalFileLock `
			-NmcHostname nmc.example.com -UserName admin

		Enables GFL on multiple paths via pipeline input.

	.OUTPUTS
		Nasuni.GlobalFileLock
		The updated GFL object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case aliases volume_guid, path, and mode are
		supported for pipeline and CSV compatibility.

	.LINK
		Get-NasuniGlobalFileLock

	.LINK
		Remove-NasuniGlobalFileLock

	.LINK
		Import-NasuniGlobalFileLock
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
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
		[Alias('path')]
		[string]$FolderPath,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[ValidateSet('optimized', 'advanced', 'asynchronous')]
		[string]$Mode,

		[switch]$NoVerify,

		[int]$VerifyTimeoutSeconds = 30,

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
			$BodyParameters = @{
				path = $FolderPath
				mode = $Mode
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/global-lock-folders/"

			if (-not $PSCmdlet.ShouldProcess(
				"GFL $Mode on path $FolderPath (volume $VolumeGuid)",
				"Enable")) {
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

			$GflStopwatch =
				[System.Diagnostics.Stopwatch]::StartNew()
			$GflTimeoutSec =
				$script:ModuleConstants.GflRetryTimeoutSec
			$GflWarnSec =
				$script:ModuleConstants.GflRetryWarnSec
			$GflDelaySec =
				$script:ModuleConstants.GflRetryDelaySec
			$GflSlowWarned = $false
			$Response = $null
			$GflApiReason = $null
			while ($true) {
				try {
					$Response =
						Invoke-NasuniRestMethod @RestParams
					if ($GflSlowWarned) {
						Write-HostMessage (
							"GFL update completed " +
							"successfully " +
							"($([Math]::Round(
								$GflStopwatch.Elapsed.TotalSeconds,
								1))s)."
						) -ForegroundColor Green
					}
					break
				} catch {
					$HttpStatus = $null
					try {
						$HttpStatus = [int](
							$_.Exception.Response.StatusCode
						)
					} catch {}
					if (-not $HttpStatus -and
						"$($_.Exception.Message)" -match
						'\((\d{3})\)') {
						$HttpStatus = [int]$Matches[1]
					}
					if (-not $GflApiReason) {
						$ErrMsg = "$($_.Exception.Message)"
						if ($ErrMsg -match
							'\(API:\s*(.+)\)\s*$') {
							$GflApiReason = $Matches[1]
						}
					}
					$GflElapsed =
						$GflStopwatch.Elapsed.TotalSeconds
					if ($HttpStatus -eq 500 -and
						$GflElapsed -lt $GflTimeoutSec) {
						if (-not $GflSlowWarned -and
							$GflElapsed -ge $GflWarnSec) {
							$ReasonSuffix =
								if ($GflApiReason) {
									" (API: $GflApiReason)"
								} else { "" }
							Write-Warning (
								"GFL update is taking " +
								"longer than " +
								"$GflWarnSec seconds." +
								"$ReasonSuffix " +
								"Will continue retrying " +
								"up to $GflTimeoutSec " +
								"seconds total."
							)
							$GflSlowWarned = $true
						}
						$DebugReason =
							if ($GflApiReason) {
								" API: $GflApiReason."
							} else { "" }
						Write-Debug (
							"GFL update returned " +
							"500.$DebugReason " +
							"Retrying in " +
							"${GflDelaySec}s " +
							"($([Math]::Round(
								$GflElapsed, 0))s " +
							"elapsed)..."
						)
						Start-Sleep -Seconds $GflDelaySec
						continue
					}
					throw
				}
			}

			if (-not $NoVerify -or $PassThru) {
				$WaitParams = @{
					Response       = $Response
					NmcHostname    = $NmcHostname
					UserName       = $UserName
					Password       = $Password
					Action         = "GFL '$FolderPath' update"
					TimeoutSeconds = $VerifyTimeoutSeconds
					ResourceUri    = $Uri
					InitialDelayMs = 3000
					FunctionName   = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						Write-Output $SyncResult.resource
					} else {
						Write-Verbose "Getting info on updated GFL..."
						$VfsSetting =
							Get-NasuniVolumeFilerSetting `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password `
							-VolumeGuid $VolumeGuid |
							Select-Object -First 1
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							NmcHostname       = $NmcHostname
							VolumeGuid        = $VolumeGuid
							FilerSerialNumber =
								$VfsSetting.filer_serial_number
							FolderPath        = $FolderPath
						}
						$Result = Get-NasuniGlobalFileLock @GetParams
						Write-Output $Result
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: " +
				"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Set Global File Lock" `
				-Context @{
					vol  = $VolumeGuid
					path = $FolderPath
					mode = $Mode
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
