function Import-NasuniNfsExport {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-create NFS exports in a Nasuni Management Console.

	.DESCRIPTION
		Reads a CSV file and creates one Nasuni NFS export per row by calling
		New-NasuniNfsExport. Boolean text values such as "TRUE" and "FALSE" are converted
		to native PowerShell booleans before submission. A sample Import-NasuniNfsExport.csv
		file is included with NasuniPoshApi.

	.PARAMETER Path
		Path to the CSV file to import. Required columns: volume_guid,
		filer_serial_number, name, path. See the sample CSV for
		optional columns.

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
		Presents an Out-GridView dialog so you can select which exports to create
		before submission.

	.PARAMETER PassThru
		Returns the newly created export object for each row.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniNfsExport -Path ".\Import-NasuniNfsExport.csv" `
			-NmcHostname nmc.example.com -UserName admin

		Creates all NFS exports defined in the CSV.

	.EXAMPLE
		Import-NasuniNfsExport -Path ".\Import-NasuniNfsExport.csv" `
			-NmcHostname nmc.example.com -UserName admin `
			-Interactive -PassThru

		Opens a grid-view picker and returns each created export object.

	.EXAMPLE
		Import-NasuniNfsExport -Path ".\Import-NasuniNfsExport.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed export.

	.OUTPUTS
		PSCustomObject. When -PassThru is specified, outputs each newly created export.

	.NOTES
		The sample CSV uses snake_case column names to match the NMC API field names
		expected by New-NasuniNfsExport.

	.LINK
		New-NasuniNfsExport

	.LINK
		Import-NasuniShare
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

	$RequiredFields = "volume_guid", "filer_serial_number", "name", "path"
	$BooleanFields = "readonly"

	$ProgressStarted = $false

	try {
		$ExportList = Import-Csv $Path
		$ImportedFields = ($ExportList | Get-Member -MemberType NoteProperty).Name

		$ImportedFieldsHash = @{}
		foreach ($Field in $ImportedFields) {
			$ImportedFieldsHash[$Field] = $true
		}

		$BooleanFieldsHash = @{}
		foreach ($Field in $BooleanFields) {
			$BooleanFieldsHash[$Field] = $true
		}

		$MissingFields = New-Object System.Collections.Generic.List[string]

		foreach ($Field in $RequiredFields) {
			if (-not $ImportedFieldsHash.ContainsKey($Field)) {
				$null = $MissingFields.Add($Field)
			}
		}

		if ($MissingFields.Count -gt 0) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Import NFS export" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		$ImportedBooleanFields = $ImportedFields | Where-Object { $BooleanFieldsHash.ContainsKey($_) }

		foreach ($Export in $ExportList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Export.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import NFS export" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
			foreach ($Field in $ImportedBooleanFields) {
				if ([string]($Export.$Field).Trim() -ne "") {
					$Export.$Field = Convert-StringToBoolean $Export.$Field
					if ($Export.$Field -ne $true -and $Export.$Field -ne $false) {
						$ErrorMsg = Format-ErrorMessage `
							-Action "Import NFS export" `
							-Context @{
								path   = $Path
								reason = "Value '$($Export.$Field)' for field '$Field' is not a valid boolean"
							}
						Write-Error $ErrorMsg
						return
					}
				}
			}
		}

		$NewExports = New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Export in $ExportList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Export.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member -NotePropertyName $Field.Name -NotePropertyValue $Field.Value
				}
			}

			$null = $NewExports.Add($Parameters)
		}

		if ($Interactive) {
			$NewExports = $NewExports |
				Out-GridView -Title "Import-NasuniNfsExport: Select Exports to Create" -OutputMode Multiple
			$NewExports | Format-Table
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewExports | Measure-Object).Count

		foreach ($Export in $NewExports) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage = "Creating '$($Export.name)'"
			$StatusMessage = "Export $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportNfsExport `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$Parameters = @{}
			foreach ($Property in $Export.PSObject.Properties) {
				$Parameters[$Property.Name] = $Property.Value
			}

			$NewExportParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				PassThru             = $PassThru
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
			}
			$AllParams = $Parameters + $NewExportParams

			Write-Verbose (
				"Creating NFS export '$($Export.name)' on path " +
				"'$($Export.path)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Export | Format-List | Out-String)

			$WhatIfTarget = (
				"NFS export $($Export.name) on volume " +
				"$($Export.volume_guid), path $($Export.path)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, "Create")) {
				continue
			}

			try {
				$NewExport = New-NasuniNfsExport @AllParams
				$SuccessCount++

				if ($PassThru) {
					Write-Output $NewExport
				}
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import NFS export" `
					-Context @{
						name = $Export.name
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
			-Action "Import NFS export" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportNfsExport `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
