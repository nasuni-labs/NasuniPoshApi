function Import-NasuniGlobalFileLock {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-enable Global File Lock on
		folder paths via the NMC API.

	.DESCRIPTION
		Reads a CSV file and enables Global File Lock on each
		folder path by calling Set-NasuniGlobalFileLock per row.
		Required CSV columns are volume_guid, path, and mode.

	.PARAMETER Path
		Path to the CSV file to import. Required columns:
		volume_guid, path, mode (optimized, advanced, or
		asynchronous).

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

	.PARAMETER Interactive
		Presents an Out-GridView dialog so you can select which
		rows to process before submission. Requires the Out-GridView
		cmdlet in an interactive Windows desktop PowerShell session
		(Windows PowerShell 5.1 or PowerShell 7 on Windows Desktop).
		Server Core, Nano Server, and headless sessions are not
		supported. If Out-GridView is missing, the command stops with a
		terminating error. Re-run without -Interactive to import without
		a picker.

	.PARAMETER NoVerify
		Skips polling the NMC message endpoint for confirmation. By default,
		each imported item is verified by polling until synced or failure.
		Use this switch for large imports where speed is preferred over
		per-item confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 30. Ignored when -NoVerify is specified.

	.EXAMPLE
		Import-NasuniGlobalFileLock `
			-Path ".\Import-NasuniGlobalFileLock.csv" `
			-NmcHostname nmc.example.com -UserName admin

		Enables GFL on all paths defined in the CSV.

	.EXAMPLE
		Import-NasuniGlobalFileLock `
			-Path ".\Import-NasuniGlobalFileLock.csv" `
			-NmcHostname nmc.example.com -UserName admin `
			-Interactive

		Opens a grid-view picker and processes selected rows.

	.EXAMPLE
		Import-NasuniGlobalFileLock `
			-Path ".\Import-NasuniGlobalFileLock.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed GFL entry.

	.OUTPUTS
		None.

	.NOTES
		The CSV uses snake_case column names matching the NMC API
		field names expected by Set-NasuniGlobalFileLock.

	.LINK
		Set-NasuniGlobalFileLock

	.LINK
		Get-NasuniGlobalFileLock

	.LINK
		Remove-NasuniGlobalFileLock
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

		[switch]$NoVerify,

		[int]$VerifyTimeoutSeconds = 30
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	$RequiredFields = "volume_guid", "path", "mode"

	$ProgressStarted = $false

	try {
		$GflList = Import-Csv $Path
		$ImportedFields = ($GflList |
			Get-Member -MemberType NoteProperty).Name

		$ImportedFieldsHash = @{}
		foreach ($Field in $ImportedFields) {
			$ImportedFieldsHash[$Field] = $true
		}

		$MissingFields =
			New-Object System.Collections.Generic.List[string]

		foreach ($Field in $RequiredFields) {
			if (-not $ImportedFieldsHash.ContainsKey($Field)) {
				$null = $MissingFields.Add($Field)
			}
		}

		if ($MissingFields.Count -gt 0) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Import GFL" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		foreach ($Gfl in $GflList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Gfl.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import GFL" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
		}

		$NewItems =
			New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Gfl in $GflList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Gfl.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member `
						-NotePropertyName $Field.Name `
						-NotePropertyValue $Field.Value
				}
			}

			$null = $NewItems.Add($Parameters)
		}

		if ($Interactive) {
			Assert-ImportInteractiveSupport -Cmdlet $PSCmdlet
			$NewItems = $NewItems |
				Out-GridView `
					-Title "Import-NasuniGlobalFileLock: Select Paths to Enable" `
					-OutputMode Multiple
			Write-ImportInteractiveSelection -SelectedRows @($NewItems) `
				-Count (@($NewItems).Count) -Label 'Global File Lock path'
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewItems | Measure-Object).Count

		foreach ($Gfl in $NewItems) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage =
				"Enabling GFL on '$($Gfl.path)'"
			$StatusMessage =
				"Path $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportGlobalFileLock `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$Parameters = @{}
			foreach ($Property in $Gfl.PSObject.Properties) {
				$Parameters[$Property.Name] = $Property.Value
			}

			$SetParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				NoVerify             = $NoVerify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
				ErrorAction          = 'Stop'
			}
			$AllParams = $Parameters + $SetParams

			Write-Verbose (
				"Enabling GFL mode '$($Gfl.mode)' on " +
				"'$($Gfl.path)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Gfl | Format-List | Out-String)

			$WhatIfTarget = (
				"GFL $($Gfl.mode) on volume " +
				"$($Gfl.volume_guid), path $($Gfl.path)"
			)
			if (-not $PSCmdlet.ShouldProcess(
				$WhatIfTarget, "Enable")) {
				continue
			}

			try {
				Set-NasuniGlobalFileLock @AllParams
				$SuccessCount++
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import GFL" `
					-Context @{
						path = $Gfl.path
						row  = $Counter
					} `
					-Exception $_
				Write-Error $ErrorMessage
			}
		}

		if ($FailedCount -gt 0) {
			Write-Warning (
				"Import completed with errors: " +
				"$SuccessCount of $TotalCount succeeded, " +
				"$FailedCount failed."
			)
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Import Global File Lock" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportGlobalFileLock `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
