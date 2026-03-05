function Import-NasuniShare {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-create SMB shares in a Nasuni Management Console.

	.DESCRIPTION
		Reads a CSV file and creates one Nasuni share per row by calling New-NasuniShare.
		Boolean text values such as "TRUE" and "FALSE" are converted to native PowerShell
		booleans before submission, so it is recommended to use Import-NasuniShare rather
		than piping Import-Csv directly to New-NasuniShare. A sample Import-NasuniShare.csv
		file is included with NasuniPoshApi.

		Use -GenerateTemplate to create a blank CSV with the correct column headers
		instead of importing data.

	.PARAMETER Path
		Path to the CSV file. When importing, this is the input file. Required
		columns: volume_guid, filer_serial_number, name, path. See the sample
		CSV for optional columns. When used with -GenerateTemplate, this is
		the output path for the new template file.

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
		Presents an Out-GridView dialog so you can select which shares to create
		before submission.

	.PARAMETER PassThru
		Returns the newly created share object for each row. Adds a follow-up
		API GET request per share, so expect a slight performance impact.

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

		Creates all shares defined in the CSV on the specified NMC.

	.EXAMPLE
		Import-NasuniShare -Path "$env:USERPROFILE\Desktop\Import-NasuniShare.csv" `
			-NmcHostname nmc.example.com -UserName admin -Interactive -PassThru

		Opens a grid-view picker and returns each created share object.

	.EXAMPLE
		Import-NasuniShare -Path ".\Import-NasuniShare.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed share.

	.OUTPUTS
		PSCustomObject. When -PassThru is specified, outputs each newly created share.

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
			"volume_guid", "filer_serial_number", "name", "path", "comment",
			"readonly", "browseable", "hide_unreadable", "fruit_enabled",
			"enable_previous_vers", "case_sensitive", "enable_snapshot_dirs",
			"mobile", "browser_access", "agl_oplocks", "smb_encrypt",
			"aio_enabled", "veto_files"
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

	$RequiredFields = "volume_guid", "filer_serial_number", "name", "path"
	$BooleanFields = "browseable", "readonly", "hide_unreadable", "fruit_enabled",
		"enable_previous_vers", "case_sensitive", "enable_snapshot_dirs", "mobile",
		"browser_access", "agl_oplocks", "aio_enabled", "shared_links_enabled",
		"link_force_password", "link_allow_rw"

	$ProgressStarted = $false

	try {
		$ShareList = Import-Csv $Path
		$ImportedFields = ($ShareList | Get-Member -MemberType NoteProperty).Name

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
				-Action "Import share" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		# Normalize all boolean values from the CSV to $true or $false
		$ImportedBooleanFields = $ImportedFields | Where-Object { $BooleanFieldsHash.ContainsKey($_) }

		foreach ($Share in $ShareList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Share.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import share" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
			foreach ($Field in $ImportedBooleanFields) {
				if ([string]($Share.$Field).Trim() -ne "") {
					$Share.$Field = Convert-StringToBoolean $Share.$Field
					if ($Share.$Field -ne $true -and $Share.$Field -ne $false) {
						$ErrorMsg = Format-ErrorMessage `
							-Action "Import share" `
							-Context @{
								path   = $Path
								reason = "Value '$($Share.$Field)' for field '$Field' is not a valid boolean"
							}
						Write-Error $ErrorMsg
						return
					}
				}
			}
		}

		$NewShares = New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Share in $ShareList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Share.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member -NotePropertyName $Field.Name -NotePropertyValue $Field.Value
				}
			}

			$null = $NewShares.Add($Parameters)
		}

		if ($Interactive) {
			$NewShares = $NewShares |
				Out-GridView -Title "Import-NasuniShare: Select Shares to Create" -OutputMode Multiple
			$NewShares | Format-Table
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewShares | Measure-Object).Count

		foreach ($Share in $NewShares) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage = "Creating '$($Share.name)'"
			$StatusMessage = "Share $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportShare `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			# Convert the PSCustomObject to a hashtable for splatting
			$Parameters = @{}
			foreach ($Property in $Share.PSObject.Properties) {
				$Parameters[$Property.Name] = $Property.Value
			}

			$NewShareParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				PassThru             = $PassThru
				ValidatePath         = $ValidatePath
				Force                = $Force
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
			}
			$AllParams = $Parameters + $NewShareParams

			Write-Verbose (
				"Creating share '$($Share.name)' on path " +
				"'$($Share.path)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Share | Format-List | Out-String)

			$WhatIfTarget = (
				"share $($Share.name) on volume " +
				"$($Share.volume_guid), path $($Share.path)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, "Create")) {
				continue
			}

			try {
				$NewShare = New-NasuniShare @AllParams
				$SuccessCount++

				if ($PassThru) {
					Write-Output $NewShare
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
