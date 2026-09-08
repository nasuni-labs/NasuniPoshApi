function Import-NasuniAutoCache {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-enable auto-cache folders on Nasuni volumes.

	.DESCRIPTION
		Reads a CSV file and enables auto-caching for each row by calling
		Set-NasuniAutoCache. Each row must specify at minimum the volume GUID,
		Nasuni Edge Appliance (NEA) serial number, and folder path. An optional mode column controls
		whether to auto-cache metadata only or both metadata and data.

	.PARAMETER Path
		Path to the CSV file to import. Required columns: volume_guid,
		filer_serial_number, path. Optional column: mode (defaults to
		"metadata" when omitted or blank).

	.PARAMETER UserName
		NMC API username. If omitted, you will be prompted interactively. Supply
		this parameter to enable password caching and unattended automation.

	.PARAMETER Password
		NMC API password. If omitted and UserName is specified, the cached
		credential is used. Avoid passing plain-text passwords in scripts; rely
		on the DPAPI-backed password cache instead.

	.PARAMETER NmcHostname
		The Nasuni Management Console hostname or IP address.

	.PARAMETER Interactive
		Presents an Out-GridView dialog so you can select which auto-cache
		entries to create before submission. Requires the Out-GridView
		cmdlet in an interactive Windows desktop PowerShell session
		(Windows PowerShell 5.1 or PowerShell 7 on Windows Desktop).
		Server Core, Nano Server, and headless sessions are not
		supported. If Out-GridView is missing, the command stops with a
		terminating error. Re-run without -Interactive to import without
		a picker.

	.PARAMETER PassThru
		Returns the API response object for each row.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniAutoCache -Path ".\Import-NasuniAutoCache.csv" `
			-NmcHostname nmc.example.com -UserName admin

		Enables auto-caching for all entries defined in the CSV.

	.EXAMPLE
		Import-NasuniAutoCache -Path ".\Import-NasuniAutoCache.csv" `
			-NmcHostname nmc.example.com -UserName admin `
			-Interactive -PassThru

		Opens a grid-view picker and returns each API response object.

	.EXAMPLE
		Import-NasuniAutoCache -Path ".\Import-NasuniAutoCache.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed auto-cache entry.

	.OUTPUTS
		PSCustomObject. When -PassThru is specified, outputs the API
		response for each auto-cache entry created.

	.NOTES
		The CSV uses snake_case column names to match the NMC API field names
		expected by Set-NasuniAutoCache.

	.LINK
		Set-NasuniAutoCache

	.LINK
		Get-NasuniAutoCache
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		[string]$Path,

		[Parameter(Position = 2)]
		[string]$UserName,

		[Parameter(Position = 3)]
		[string]$Password,

		[Parameter(Position = 4, Mandatory = $true)]
		[string]$NmcHostname,

		[switch]$Interactive,

		[switch]$PassThru,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	$RequiredFields = "volume_guid", "filer_serial_number", "path"

	$ProgressStarted = $false

	try {
		$AutoCacheList = Import-Csv $Path
		$ImportedFields = ($AutoCacheList | Get-Member -MemberType NoteProperty).Name

		$ImportedFieldsHash = @{}
		foreach ($Field in $ImportedFields) {
			$ImportedFieldsHash[$Field] = $true
		}

		$MissingFields = New-Object System.Collections.Generic.List[string]

		foreach ($Field in $RequiredFields) {
			if (-not $ImportedFieldsHash.ContainsKey($Field)) {
				$null = $MissingFields.Add($Field)
			}
		}

		if ($MissingFields.Count -gt 0) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Import auto-cache" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		foreach ($Entry in $AutoCacheList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Entry.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import auto-cache" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
		}

		$NewEntries = New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Entry in $AutoCacheList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Entry.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member -NotePropertyName $Field.Name -NotePropertyValue $Field.Value
				}
			}

			$null = $NewEntries.Add($Parameters)
		}

		if ($Interactive) {
			Assert-ImportInteractiveSupport -Cmdlet $PSCmdlet
			$NewEntries = $NewEntries |
				Out-GridView -Title "Import-NasuniAutoCache: Select Auto-Cache Entries to Create" -OutputMode Multiple
			Write-ImportInteractiveSelection -SelectedRows @($NewEntries) `
				-Count (@($NewEntries).Count) -Label 'auto-cache entry'
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewEntries | Measure-Object).Count

		foreach ($Entry in $NewEntries) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage = "Enabling auto-cache for '$($Entry.path)'"
			$StatusMessage = "Entry $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportAutoCache `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$AutoCacheMode = if ($ImportedFieldsHash.ContainsKey('mode') -and
				"$($Entry.mode)".Trim() -ne "") {
				$Entry.mode
			} else {
				"metadata"
			}

			$SetParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				VolumeGuid           = $Entry.volume_guid
				FilerSerialNumber    = $Entry.filer_serial_number
				FolderPath           = $Entry.path
				Mode                 = $AutoCacheMode
				PassThru             = $PassThru
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
				ErrorAction          = 'Stop'
			}

			Write-Verbose (
				"Enabling auto-cache for path '$($Entry.path)' on volume " +
				"'$($Entry.volume_guid)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Entry | Format-List | Out-String)

			$WhatIfTarget = (
				"auto-cache on volume $($Entry.volume_guid), " +
				"NEA $($Entry.filer_serial_number), path $($Entry.path)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, "Enable")) {
				continue
			}

			try {
				$Result = Set-NasuniAutoCache @SetParams
				$SuccessCount++

				if ($PassThru) {
					Write-Output $Result
				}
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import auto-cache" `
					-Context @{
						path = $Entry.path
						row  = $Counter
					} `
					-Exception $_
				Write-Error $ErrorMessage
			}
		}

		if ($FailedCount -gt 0) {
			Write-Warning ("Import completed with errors: " +
				"$SuccessCount of $TotalCount succeeded, $FailedCount failed.")
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Import auto-cache" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportAutoCache `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
