function Import-NasuniVolume {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-create volumes in a Nasuni Management Console.

	.DESCRIPTION
		Reads a CSV file and creates one Nasuni volume per row by calling New-NasuniVolume.
		Boolean text values such as "TRUE" and "FALSE" are converted to native PowerShell
		booleans before submission, so it is recommended to use Import-NasuniVolume rather
		than piping Import-Csv directly to New-NasuniVolume. A sample Import-NasuniVolume.csv
		file is included with NasuniPoshApi.

		Use -GenerateTemplate to create a blank CSV with the correct column headers
		instead of importing data.

	.PARAMETER Path
		Path to the CSV file. When importing, this is the input file. Required
		columns: filer_serial_number, name, provider_short_name. See the sample
		CSV for optional columns. When used with -GenerateTemplate, this is the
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
		Presents an Out-GridView dialog so you can select which volumes to create
		before submission.

	.PARAMETER PassThru
		Returns the newly created volume object for each row. Adds a follow-up
		API GET request per volume, so expect a slight performance impact.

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

		Creates all volumes defined in the CSV on the specified NMC.

	.EXAMPLE
		Import-NasuniVolume -Path "$env:USERPROFILE\Desktop\Import-NasuniVolume.csv" `
			-NmcHostname nmc.example.com -UserName admin -Interactive -PassThru

		Opens a grid-view picker and returns each created volume object.

	.EXAMPLE
		Import-NasuniVolume -Path ".\Import-NasuniVolume.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed volume.

	.OUTPUTS
		PSCustomObject. When -PassThru is specified, outputs each newly created volume.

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
			"filer_serial_number", "name", "provider_short_name",
			"permissions_policy", "protocols", "cred_uuid", "cred_name",
			"location", "storage_class", "authenticated_access", "policy",
			"create_new_key", "key_name", "create_default_access_point",
			"case_sensitive", "comment"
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

	$RequiredFields = "filer_serial_number", "name", "provider_short_name"
	$BooleanFields = "authenticated_access", "create_new_key",
		"create_default_access_point", "case_sensitive"

	$ProgressStarted = $false

	try {
		$VolumeList = Import-Csv $Path
		$ImportedFields = ($VolumeList | Get-Member -MemberType NoteProperty).Name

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
				-Action "Import volume" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		$ImportedBooleanFields = $ImportedFields | Where-Object { $BooleanFieldsHash.ContainsKey($_) }

		foreach ($Volume in $VolumeList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Volume.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import volume" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
			foreach ($Field in $ImportedBooleanFields) {
				if ([string]($Volume.$Field).Trim() -ne "") {
					$Volume.$Field = Convert-StringToBoolean $Volume.$Field
					if ($Volume.$Field -ne $true -and $Volume.$Field -ne $false) {
						$ErrorMsg = Format-ErrorMessage `
							-Action "Import volume" `
							-Context @{
								path   = $Path
								reason = "Value '$($Volume.$Field)' for field '$Field' is not a valid boolean"
							}
						Write-Error $ErrorMsg
						return
					}
				}
			}
		}

			$NewVolumes = New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Volume in $VolumeList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Volume.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member -NotePropertyName $Field.Name -NotePropertyValue $Field.Value
				}
			}

			$null = $NewVolumes.Add($Parameters)
		}

		if ($Interactive) {
			$NewVolumes = $NewVolumes |
				Out-GridView -Title "Import-NasuniVolume: Select Volumes to Create" -OutputMode Multiple
			$NewVolumes | Format-Table
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewVolumes | Measure-Object).Count

		foreach ($Volume in $NewVolumes) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage = "Creating '$($Volume.name)'"
			$StatusMessage = "Volume $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportVolume `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$Parameters = @{}
			foreach ($Property in $Volume.PSObject.Properties) {
				if ($Property.Name -eq 'auto_provision_cred') { continue }
				$Parameters[$Property.Name] = $Property.Value
			}

			$NewVolumeParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				PassThru             = $PassThru
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
			}
			$AllParams = $Parameters + $NewVolumeParams

			Write-Verbose (
				"Creating volume '$($Volume.name)' on NEA " +
				"'$($Volume.filer_serial_number)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Volume | Format-List | Out-String)

			$WhatIfTarget = (
				"volume $($Volume.name) on NEA " +
				"$($Volume.filer_serial_number)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, "Create")) {
				continue
			}

			try {
				$NewVolume = New-NasuniVolume @AllParams
				$SuccessCount++

				if ($PassThru) {
					Write-Output $NewVolume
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
