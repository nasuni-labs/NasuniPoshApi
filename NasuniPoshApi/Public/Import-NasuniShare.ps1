function Import-NasuniShare {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-create or update SMB shares.

	.DESCRIPTION
		Reads a CSV file and processes one row at a time. A row with
		non-blank id, volume_guid, and filer_serial_number calls
		Set-NasuniShare. Any other complete create row calls
		New-NasuniShare. A populated id without volume_guid or
		filer_serial_number is a per-row error. Permission lists use semicolon-separated cells (authall,
		ro_users, rw_users, deny_users, ro_groups, rw_groups,
		deny_groups). A blank permission cell is omitted. The whole
		cell #CLEAR wipes that list or optional string.

		Use -GenerateTemplate to create a blank CSV with the correct column headers
		instead of importing data.

	.PARAMETER Path
		Path to the CSV file. When importing, this is the input file.
		Create rows require volume_guid (or guid), filer_serial_number,
		name, and path. Update rows require id, volume_guid, and
		filer_serial_number. See the sample CSV for optional columns.
		When used with -GenerateTemplate, this is the output path
		for the new template file.

	.PARAMETER GenerateTemplate
		Creates a blank CSV template at the specified -Path with all supported
		column headers and exits without importing. Use this to bootstrap a new
		import file when the sample CSV is not available.

	.PARAMETER UserName
		NMC API username. If omitted, you will be prompted interactively. Supply
		this parameter to enable password caching and unattended automation.

	.PARAMETER Password
		NMC API password. If omitted and UserName is specified, the cached
		credential is used. Avoid passing plain-text passwords in scripts; rely
		on the DPAPI-backed password cache instead.

	.PARAMETER NmcHostname
		The Nasuni Management Console hostname or IP address. Required for every
		API call.

	.PARAMETER Interactive
		Presents an Out-GridView dialog so you can select which shares
		to create or update before submission. Requires the Out-GridView
		cmdlet in an interactive Windows desktop PowerShell session
		(Windows PowerShell 5.1 or PowerShell 7 on Windows Desktop).
		Server Core, Nano Server, and headless sessions are not
		supported. If Out-GridView is missing, the command stops with a
		terminating error. Re-run without -Interactive to import without
		a picker.

	.PARAMETER PassThru
		Returns the share object for each imported row after the
		operation completes. Adds a follow-up API GET request per
		share, so expect a slight performance impact.

	.PARAMETER ValidatePath
		Checks whether each share's path exists on the volume before creating
		the share. If a path does not exist, a non-terminating error is raised.
		If a path exists but differs in case, you are prompted to confirm the
		correction. Use -Force to auto-accept all case corrections in bulk.

	.PARAMETER Force
		Suppresses the confirmation prompt when -ValidatePath detects a case
		mismatch and automatically applies the corrected path. Recommended for
		unattended bulk imports.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniShare -GenerateTemplate -Path ".\Import-NasuniShare.csv"

		Creates a blank CSV template with all supported column headers.

	.EXAMPLE
		Import-NasuniShare -Path ".\Import-NasuniShare.csv" -NmcHostname nmc.example.com -UserName admin

		Creates or updates shares defined in the CSV on the specified NMC.

	.EXAMPLE
		Import-NasuniShare -Path "$env:USERPROFILE\Desktop\Import-NasuniShare.csv" `
			-NmcHostname nmc.example.com -UserName admin -Interactive -PassThru

		Opens a grid-view picker and returns each imported share object.

	.EXAMPLE
		Import-NasuniShare -Path ".\Import-NasuniShare.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed share.

	.OUTPUTS
		None. When -PassThru is specified, outputs each created or
		updated share object after the operation completes.

	.NOTES
		The sample CSV uses snake_case column names (volume_guid, filer_serial_number)
		to match the NMC API field names expected by New-NasuniShare.

	.LINK
		New-NasuniShare

	.LINK
		Import-NasuniVolume
	#>
	[CmdletBinding(DefaultParameterSetName = 'Import', SupportsShouldProcess = $true)]
	param (
		[Parameter(ParameterSetName = 'Import', Position = 1, Mandatory = $true)]
		[Parameter(ParameterSetName = 'Template', Position = 1, Mandatory = $true)]
		[string]$Path,

		[Parameter(ParameterSetName = 'Template', Mandatory = $true)]
		[switch]$GenerateTemplate,

		[Parameter(ParameterSetName = 'Import', Position = 2)]
		[string]$UserName,

		[Parameter(ParameterSetName = 'Import', Position = 3)]
		[string]$Password,

		[Parameter(ParameterSetName = 'Import', Position = 4, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ParameterSetName = 'Import')]
		[switch]$Interactive,

		[Parameter(ParameterSetName = 'Import')]
		[switch]$PassThru,

		[Parameter(ParameterSetName = 'Import')]
		[switch]$ValidatePath,

		[Parameter(ParameterSetName = 'Import')]
		[switch]$Force,

		[Parameter(ParameterSetName = 'Import')]
		[switch]$Verify,

		[Parameter(ParameterSetName = 'Import')]
		[int]$VerifyTimeoutSeconds = 600
	)

	if ($GenerateTemplate) {
		$Headers = @(
			"id", "volume_guid", "filer_serial_number", "name", "path",
			"comment", "readonly", "browseable", "hide_unreadable",
			"fruit_enabled", "enable_previous_vers", "case_sensitive",
			"enable_snapshot_dirs", "mobile", "browser_access",
			"agl_oplocks", "smb_encrypt", "aio_enabled", "veto_files",
			"authall", "ro_users", "rw_users", "deny_users",
			"ro_groups", "rw_groups", "deny_groups"
		) -join ","

		if ($PSCmdlet.ShouldProcess($Path, "Generate template CSV")) {
			Set-Content -Path $Path -Value $Headers -Encoding UTF8
			Get-Item -Path $Path
		}
		return
	}

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	$ProgressStarted = $false

	try {
		$ShareList = Import-Csv $Path
		if (-not $ShareList) {
			return
		}
		$ShareList = @($ShareList)

		$ResolvedRows = New-Object System.Collections.Generic.List[PSCustomObject]
		$CreateCount = 0
		$UpdateCount = 0
		$OmittedNames = New-Object System.Collections.Generic.List[string]
		$CreateIgnored = New-Object System.Collections.Generic.List[string]

		$RowNumber = 0
		foreach ($Share in $ShareList) {
			$RowNumber++
			$Resolved = Resolve-ImportRow -Resource Share -Row $Share
			if ($Resolved.Mode -eq 'Error') {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Import share" `
					-Context @{
						path   = $Path
						row    = $RowNumber
						reason = $Resolved.ErrorReason
					}
				Write-Error $ErrorMsg
				continue
			}
			if ($Resolved.Mode -eq 'Create') {
				$CreateCount++
				# Legacy workbook compatibility: pre-flatten exports carried
				# a JSON auth blob. Import never parses it. This warning
				# exists so create rows in mixed old/new workbooks do not
				# silently skip ACLs. A future release may remove it once
				# bulletin sunset allows assuming flat columns only.
				if ($null -ne (Get-CsvCell -Row $Share -Name 'auth')) {
					$CreateIgnored.Add('auth')
				}
			} else {
				$UpdateCount++
				foreach ($Name in @($Resolved.Omitted)) {
					$OmittedNames.Add($Name)
				}
			}
			$null = $ResolvedRows.Add(
				(New-Object PSObject -Property @{
					Row      = $Share
					Resolved = $Resolved
					Number   = $RowNumber
				})
			)
		}

		if ($UpdateCount -gt 0 -or $OmittedNames.Count -gt 0) {
			$DistinctOmitted = @($OmittedNames | Select-Object -Unique)
			$OmitText = if ($DistinctOmitted.Count -gt 0) {
				" Update rows omitted populated columns: " +
				($DistinctOmitted -join ', ') + "."
			} else {
				""
			}
			Write-Warning (
				"Import classified $CreateCount create row(s) and " +
				"$UpdateCount update row(s).$OmitText"
			)
		}

		if ($CreateIgnored.Count -gt 0) {
			$DistinctCreateIgnored = @($CreateIgnored | Select-Object -Unique)
			Write-Warning (
				"Create row(s) ignored populated column: " +
				($DistinctCreateIgnored -join ', ') + ". " +
				"Use the flat ACL columns (authall, ro_users, " +
				"rw_users, deny_users, ro_groups, rw_groups, " +
				"deny_groups) instead of a JSON auth cell."
			)
		}

		$WorkItems = $ResolvedRows
		if ($Interactive) {
			Assert-ImportInteractiveSupport -Cmdlet $PSCmdlet
			$PickerIndex = 0
			$Picker = foreach ($Item in $ResolvedRows) {
				$Item.Row | Add-Member -NotePropertyName '_import_mode' `
					-NotePropertyValue $Item.Resolved.Mode -Force
				$Item.Row | Add-Member -NotePropertyName '_import_row_index' `
					-NotePropertyValue $PickerIndex -PassThru -Force
				$PickerIndex++
			}
			$Selected = $Picker |
				Out-GridView -Title "Import-NasuniShare: Select rows" `
				-OutputMode Multiple
			$WorkItems = Select-ImportWorkItems `
				-ResolvedRows $ResolvedRows -Selected $Selected
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($WorkItems | Measure-Object).Count

		foreach ($Item in $WorkItems) {
			$Counter++
			$Share = $Item.Row
			$Resolved = $Item.Resolved
			$IsUpdate = $Resolved.Mode -eq 'Update'
			$Verb = if ($IsUpdate) { 'Update' } else { 'Create' }

			$PercentComplete = if ($TotalCount -gt 0) {
				($Counter / $TotalCount) * 100
			} else { 0 }
			$ActivityMessage = "$Verb '$($Share.name)'"
			$StatusMessage = "Share $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportShare `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$AllParams = @{}
			foreach ($Key in $Resolved.Splat.Keys) {
				$AllParams[$Key] = $Resolved.Splat[$Key]
			}
			$AllParams['NmcHostname'] = $NmcHostname
			$AllParams['UserName'] = $UserName
			$AllParams['Password'] = $Password
			$AllParams['PassThru'] = $PassThru
			$AllParams['Verify'] = $Verify
			$AllParams['VerifyTimeoutSeconds'] = $VerifyTimeoutSeconds
			$AllParams['ErrorAction'] = 'Stop'
			if (-not $IsUpdate) {
				$AllParams['ValidatePath'] = $ValidatePath
				$AllParams['Force'] = $Force
			}

			Write-Verbose (
				"$Verb share '$($Share.name)' " +
				"($Counter of $TotalCount)"
			)
			Write-Debug ($Share | Format-List | Out-String)

			$WhatIfTarget = (
				"share $($Share.name) on volume " +
				"$($Share.volume_guid), path $($Share.path)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, $Verb)) {
				continue
			}

			try {
				if ($IsUpdate) {
					$ResultObj = Set-NasuniShare @AllParams
				} else {
					$ResultObj = New-NasuniShare @AllParams
				}
				$SuccessCount++

				if ($PassThru) {
					Write-Output $ResultObj
				}
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import share" `
					-Context @{
						name = $Share.name
						row  = $Item.Number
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
			-Action "Import share" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportShare `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
