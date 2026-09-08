function Import-NasuniVolume {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-create or update volumes.

	.DESCRIPTION
		Reads a CSV file and processes one row at a time. A row with
		a non-blank guid or volume_guid calls Set-NasuniVolume.
		Other complete rows call New-NasuniVolume. Volume update
		rows accept quota or remote-access columns, not both. Name,
		provider, protocols, and filer_access on an update row are
		ignored. Create rows with quota or remote access do not
		update an existing same-named volume; use guid or
		volume_guid to update. Boolean text values such as "TRUE"
		and "FALSE" are converted to native PowerShell booleans. A
		sample Import-NasuniVolume.csv file is included with
		NasuniPoshApi.

		Use -GenerateTemplate to create a blank CSV with the correct column headers
		instead of importing data.

	.PARAMETER Path
		Path to the CSV file. When importing, this is the input file.
		Create rows require filer_serial_number, name, and
		provider_short_name. Update rows require guid or
		volume_guid plus either quota or a complete remote access
		pair (remote_access_enabled and access_permissions). A row
		cannot set quota and remote access together. Create rows
		may include quota or remote access columns; Import runs
		New-NasuniVolume then Set-NasuniVolume for that row.
		Create rows with quota or remote access do not update an
		existing same-named volume; use guid or volume_guid to
		update. When used with -GenerateTemplate, this is the
		output path for the new template file.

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
		Presents an Out-GridView dialog so you can select which volumes
		to create or update before submission. Requires the Out-GridView
		cmdlet in an interactive Windows desktop PowerShell session
		(Windows PowerShell 5.1 or PowerShell 7 on Windows Desktop).
		Server Core, Nano Server, and headless sessions are not
		supported. If Out-GridView is missing, the command stops with a
		terminating error. Re-run without -Interactive to import without
		a picker.

	.PARAMETER PassThru
		Returns the volume object for each imported row after the
		operation completes. Adds a follow-up API GET request per
		volume, so expect a slight performance impact.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniVolume -GenerateTemplate -Path ".\Import-NasuniVolume.csv"

		Creates a blank CSV template with all supported column headers.

	.EXAMPLE
		Import-NasuniVolume -Path ".\Import-NasuniVolume.csv" -NmcHostname nmc.example.com -UserName admin

		Creates or updates volumes defined in the CSV on the specified NMC.

	.EXAMPLE
		Import-NasuniVolume -Path "$env:USERPROFILE\Desktop\Import-NasuniVolume.csv" `
			-NmcHostname nmc.example.com -UserName admin -Interactive -PassThru

		Opens a grid-view picker and returns each imported volume object.

	.EXAMPLE
		Import-NasuniVolume -Path ".\Import-NasuniVolume.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed volume.

	.OUTPUTS
		None. When -PassThru is specified, outputs each created or
		updated volume object after the operation completes.

	.NOTES
		The CSV uses snake_case column names for pipeline compatibility
		(e.g. filer_serial_number, name, provider_short_name). The
		cred_name column is an alternative to cred_uuid: provide the
		credential display name and New-NasuniVolume resolves the UUID
		automatically using the provider_short_name column. If both
		cred_uuid and cred_name are provided, they must refer to the
		same credential.

	.LINK
		New-NasuniVolume

	.LINK
		Import-NasuniShare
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
		[switch]$Verify,

		[Parameter(ParameterSetName = 'Import')]
		[int]$VerifyTimeoutSeconds = 600
	)

	if ($GenerateTemplate) {
		$Headers = @(
			"guid", "filer_serial_number", "name", "provider_short_name",
			"permissions_policy", "protocols", "cred_uuid", "cred_name",
			"location", "storage_class", "authenticated_access", "policy",
			"create_new_key", "key_name", "create_default_access_point",
			"case_sensitive", "comment",
			"quota", "remote_access_enabled", "access_permissions"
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
		$RowList = Import-Csv $Path
		if (-not $RowList) {
			return
		}
		$RowList = @($RowList)

		$ResolvedRows = New-Object System.Collections.Generic.List[PSCustomObject]
		$CreateCount = 0
		$UpdateCount = 0
		$OmittedNames = New-Object System.Collections.Generic.List[string]

		$RowNumber = 0
		foreach ($Volume in $RowList) {
			$RowNumber++
			$Resolved = Resolve-ImportRow -Resource Volume -Row $Volume
			if ($Resolved.Mode -eq 'Error') {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Import volume" `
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
			} else {
				$UpdateCount++
				foreach ($Name in @($Resolved.Omitted)) {
					$OmittedNames.Add($Name)
				}
			}
			$null = $ResolvedRows.Add(
				(New-Object PSObject -Property @{
					Row      = $Volume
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
				Out-GridView -Title "Import volume: Select rows" `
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
			$Volume = $Item.Row
			$Resolved = $Item.Resolved
			$IsUpdate = $Resolved.Mode -eq 'Update'
			$Verb = if ($IsUpdate) { 'Update' } else { 'Create' }

			$PercentComplete = if ($TotalCount -gt 0) {
				($Counter / $TotalCount) * 100
			} else { 0 }
			$ActivityMessage = "$Verb '$($Volume.name)'"
			$StatusMessage = "Volume $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportVolume `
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
			$FollowUp = $Resolved.FollowUpSplat
			$HasFollowUp = $FollowUp -and ($FollowUp.Keys.Count -gt 0)
			$AllParams['PassThru'] = ($PassThru -or (-not $IsUpdate -and $HasFollowUp))
			$AllParams['Verify'] = $Verify
			$AllParams['VerifyTimeoutSeconds'] = $VerifyTimeoutSeconds
			$AllParams['ErrorAction'] = 'Stop'

			Write-Verbose (
				"$Verb volume '$($Volume.name)' " +
				"($Counter of $TotalCount)"
			)
			Write-Debug ($Volume | Format-List | Out-String)

			$WhatIfTarget = "${Verb} $($Volume.name)"
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, $Verb)) {
				continue
			}

			try {
				if ($IsUpdate) {
					$ResultObj = Set-NasuniVolume @AllParams
				} else {
					# Create+follow-up must not PATCH an existing
					# same-named volume. New-NasuniVolume can
					# PassThru an existing volume; Import would then
					# Set quota or remote access on it.
					if ($HasFollowUp) {
						$ExistingByName = @(
							Get-NasuniVolume `
								-NmcHostname $NmcHostname `
								-UserName $UserName `
								-Password $Password `
								-ErrorAction Stop |
							Where-Object {
								$_.PSObject.Properties['name'] -and
								$_.name -eq $Volume.name
							}
						)
						if ($ExistingByName.Count -gt 0) {
							Write-Error (
								"Volume '$($Volume.name)' already " +
								"exists. Create rows with quota or " +
								"remote access do not update " +
								"existing volumes. Use guid or " +
								"volume_guid to update (row " +
								"$($Item.Number))."
							)
							$FailedCount++
							continue
						}
					}

					$Created = New-NasuniVolume @AllParams
					if ($HasFollowUp) {
						$SetParams = @{}
						foreach ($Key in $FollowUp.Keys) {
							$SetParams[$Key] = $FollowUp[$Key]
						}
						$SetParams['NmcHostname'] = $NmcHostname
						$SetParams['UserName'] = $UserName
						$SetParams['Password'] = $Password
						$SetParams['VolumeGuid'] = $Created.guid
						$SetParams['Verify'] = $Verify
						$SetParams['VerifyTimeoutSeconds'] = $VerifyTimeoutSeconds
						$SetParams['PassThru'] = $PassThru
						$SetParams['ErrorAction'] = 'Stop'
						try {
							$ResultObj = Set-NasuniVolume @SetParams
						} catch {
							$FollowUpMsg = Format-ErrorMessage `
								-Action "Import volume follow-up update" `
								-Context @{
									name = $Volume.name
									guid = $Created.guid
									row  = $Item.Number
								} `
								-Exception $_
							Write-Error (
								"Volume '$($Volume.name)' was created " +
								"(guid $($Created.guid)) but the follow-up " +
								"update failed: $FollowUpMsg"
							)
							$FailedCount++
							continue
						}
					} else {
						$ResultObj = $Created
					}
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
					-Action "Import volume" `
					-Context @{
						name = $Volume.name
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
			-Action "Import volume" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportVolume `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
