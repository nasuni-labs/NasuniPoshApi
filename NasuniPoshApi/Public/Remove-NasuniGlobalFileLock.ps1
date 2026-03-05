function Remove-NasuniGlobalFileLock {
	<#
	.SYNOPSIS
		Disables Global File Lock (GFL) on a folder path via the
		NMC API.

	.DESCRIPTION
		Sends a DELETE request to disable Global File Lock on the
		specified folder path. The path is appended directly to
		the URL. The request is non-blocking; the NMC returns 202
		Accepted and the Nasuni Edge Appliance (NEA) processes the change
		asynchronously. This is a destructive operation; GFL
		protection will be removed from the folder.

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
		slashes (e.g. "/Data/Projects"). The path is appended
		directly to the DELETE URL.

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
		returns $true to the pipeline.

	.EXAMPLE
		Remove-NasuniGlobalFileLock -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FolderPath '/Data'

		Disables GFL on the /Data folder.

	.EXAMPLE
		$paths | Remove-NasuniGlobalFileLock `
			-NmcHostname nmc.example.com -UserName admin

		Disables GFL on multiple paths via pipeline input.

	.OUTPUTS
		None.

	.NOTES
		Snake_case aliases volume_guid and path are supported for
		pipeline compatibility. FilerSerialNumber is not required
		for this endpoint.

	.LINK
		Get-NasuniGlobalFileLock

	.LINK
		Set-NasuniGlobalFileLock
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
		[Alias('path')]
		[string]$FolderPath,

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
			$PathReplace = $FolderPath -replace ('\\', '/')
			$PathEncoded = ConvertTo-EncodedPathSegments -Path $PathReplace

			if (-not $PSCmdlet.ShouldProcess(
				"GFL on path $PathReplace (volume $VolumeGuid)",
				"Remove")) {
				return
			}

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/global-lock-folders$PathEncoded"

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Delete'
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
							"GFL removal completed " +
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
								"GFL removal is taking " +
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
							"GFL removal returned " +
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
					Action         = "GFL '$PathReplace' removal"
					TimeoutSeconds = $VerifyTimeoutSeconds
					ResourceUri    = $Uri
					InitialDelayMs = 1000
					FunctionName   = $MyInvocation.MyCommand.Name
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
				-Action "Remove Global File Lock" `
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
