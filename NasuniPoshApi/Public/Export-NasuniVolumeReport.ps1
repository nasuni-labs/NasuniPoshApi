function Export-NasuniVolumeReport {
	<#
	.SYNOPSIS
		Exports a Nasuni Volume Report to CSV, XLSX, or both
		formats and optionally sends the results by e-mail.

	.DESCRIPTION
		Calls Get-NasuniVolumeReport internally to generate volume
		and optional subfolder reports from a Nasuni Management
		Console. The results are separated by type, sorted, and
		saved to CSV, XLSX, or both, depending on the -Format
		parameter. XLSX requires the ImportExcel module.

		Generated files follow the naming pattern:
		  NVR_Volumes_{CustomerName}_{DateStamp}.csv/.xlsx
		  NVR_Subfolders_{CustomerName}_{DateStamp}.csv/.xlsx

		When -VolumePath or -SubfolderPath is provided, the given
		path overrides the auto-generated filename for that report
		type. Any file extension is stripped and replaced with the
		appropriate extension for the selected -Format. These
		override paths are validated through Resolve-ExportPath.

		By default the list of generated file paths is sent down
		the pipeline; use -PassThru to send the collected report
		objects instead.

	.PARAMETER UserName
		NMC API username. Supply this parameter to enable password
		caching for unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead.

	.PARAMETER NmcHostname
		The NMC hostname or IP address.

	.PARAMETER CustomerName
		Identifier used in auto-generated filenames and the
		e-mail subject line. Defaults to the NMC hostname when
		omitted.

	.PARAMETER OutputFolderPath
		Folder for auto-generated report files. Created
		automatically if it does not exist. Defaults to the
		module data path. Relative paths are resolved against
		the current directory. Ignored for any report whose
		path is explicitly set via -VolumePath or
		-SubfolderPath.

	.PARAMETER VolumePath
		Optional override for the volume report file path.
		When provided, replaces the auto-generated volume
		filename. Any extension is stripped and the correct
		extension for the selected -Format is applied.
		Relative paths are resolved against the current
		directory. Parent directories are created as needed.
		When omitted, the volume filename is auto-generated
		from OutputFolderPath, CustomerName, and a date stamp.

	.PARAMETER SubfolderPath
		Optional override for the subfolder report file path.
		Behaves the same as -VolumePath but for the subfolder
		report. Only relevant when -FolderDepth is greater
		than 0. When omitted, the subfolder filename is
		auto-generated from OutputFolderPath, CustomerName,
		and a date stamp.

	.PARAMETER FolderDepth
		Subfolder scan depth passed to Get-NasuniVolumeReport.
		0 = volume-level only (default).

	.PARAMETER ExcludeFolder
		Folder exclusion patterns passed to
		Get-NasuniVolumeReport. Default: ".nasuni".

	.PARAMETER IncludeFolder
		Folder inclusion patterns passed to
		Get-NasuniVolumeReport. Default: "*".

	.PARAMETER IncludeVolume
		Volume name or GUID patterns to include. Passed through
		to Get-NasuniVolumeReport. Default: "*".

	.PARAMETER ExcludeVolume
		Volume name or GUID patterns to exclude. Passed through
		to Get-NasuniVolumeReport.

	.PARAMETER IncludeShare
		Share name patterns to include for subfolder scanning.
		Passed through to Get-NasuniVolumeReport. Default: "*".

	.PARAMETER ExcludeShare
		Share name patterns to exclude from subfolder scanning.
		Passed through to Get-NasuniVolumeReport.

	.PARAMETER NoRetry
		Disables retry logic for network errors.

	.PARAMETER MaxRetries
		Maximum retry attempts for network errors. Default: 4.

	.PARAMETER RetryDelay
		Initial retry delay in milliseconds. Default: 1000.

	.PARAMETER IncludePending
		Enables best-effort estimation of pending data in the
		volume report. Passed through to Get-NasuniVolumeReport.
		See Get-NasuniVolumeReport help for details and caveats.

	.PARAMETER PageSize
		Number of items per API page. When omitted or 0, the
		API chooses its default page size. Alias: -Limit.

	.PARAMETER First
		Return only the first N items from the API. Stops
		pagination early for efficiency.

	.PARAMETER Last
		Return only the last N items from the API. Calculates
		the correct offset to avoid fetching the full dataset.

	.PARAMETER Format
		The output file format. Valid values are CSV, XLSX, and
		All. Defaults to CSV. XLSX requires the ImportExcel
		module.

	.PARAMETER PassThru
		When specified, sends the collected report objects down
		the pipeline instead of the file paths.

	.PARAMETER UseSsl
		Use STARTTLS when sending mail. Required for Office 365
		and most modern providers.

	.PARAMETER SmtpFromAddress
		The From address for the SMTP message.

	.PARAMETER SmtpToAddress
		One or more recipient addresses. Accepts an array or a
		single string with comma/semicolon-separated addresses.

	.PARAMETER SmtpCcAddress
		One or more CC addresses. Same format as SmtpToAddress.

	.PARAMETER SmtpBccAddress
		One or more BCC addresses. Same format as SmtpToAddress.

	.PARAMETER SmtpServer
		The DNS name or IP address of the SMTP server.

	.PARAMETER SmtpPort
		The SMTP port number. When omitted, the port is chosen
		automatically: 587 when -UseSsl, 25 otherwise.

	.PARAMETER SmtpUserName
		The username for SMTP authentication.

	.PARAMETER SmtpPassword
		The password for SMTP authentication.

	.PARAMETER MailSubject
		The subject line for the e-mail. Defaults to a string
		that includes the customer name.

	.PARAMETER MaxAttachmentSizeMB
		Maximum total attachment size in megabytes. When the
		combined size of all files exceeds this limit, the
		message is not sent and a warning is written. Set to
		0 to disable the check. Defaults to 25 MB.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso"

		Generates volume-level CSV report files.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -FolderDepth 2 -Format All `
			-CustomerName "Contoso"

		Generates volume and subfolder CSV + XLSX reports.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -PassThru |
			Where-Object { $_."Protected Bytes" -gt 1TB }

		Exports the report and passes volume objects to the
		pipeline for further filtering.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-VolumePath "C:\Reports\ContosoVolumes"

		Generates the volume CSV to
		C:\Reports\ContosoVolumes.csv instead of the default
		auto-generated path.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -FolderDepth 2 -Format All `
			-VolumePath "C:\Reports\Volumes" `
			-SubfolderPath "C:\Reports\Subfolders"

		Generates both CSV and XLSX for volumes and subfolders
		at the specified base paths (Volumes.csv, Volumes.xlsx,
		Subfolders.csv, Subfolders.xlsx).

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-SmtpFromAddress noreply@example.com `
			-SmtpToAddress ops@example.com `
			-SmtpServer smtp.office365.com -UseSsl

		Generates CSV reports and e-mails them as attachments.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-IncludeVolume "ProjectData_*", "Archive_*"

		Reports only volumes whose names start with
		"ProjectData_" or "Archive_". The pattern is matched
		case-insensitively against both volume name and GUID.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-ExcludeVolume "Test_*", "Dev_*"

		Reports all volumes except those whose names start with
		"Test_" or "Dev_".

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-IncludeVolume "ProjectData_*" `
			-ExcludeVolume "ProjectData_Archive"

		Combines include and exclude. Include is evaluated first,
		then exclude removes matches from the included set.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-FolderDepth 1 `
			-ExcludeFolder ".nasuni", "System Volume Information"

		Reports subfolder sizes at depth 1, excluding the
		".nasuni" and "System Volume Information" folders.
		".nasuni" is always excluded automatically even if not
		listed.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-FolderDepth 1 -IncludeFolder "Projects", "Data"

		Scans only the "Projects" and "Data" subfolders on each
		volume. IncludeFolder is evaluated before ExcludeFolder.

	.EXAMPLE
		Export-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -CustomerName "Contoso" `
			-IncludeVolume "Finance*" -FolderDepth 2 `
			-ExcludeFolder ".nasuni", "temp" `
			-ExcludeShare "admin$"

		Combines all filter types: includes only Finance volumes,
		scans subfolders to depth 2, excludes "temp" folders, and
		skips the "admin$" share when selecting Edge Appliances
		for subfolder scanning.

	.OUTPUTS
		System.String[]
		The paths to the exported files (default behavior).

		System.Object[]
		The collected report objects when -PassThru is specified.

	.LINK
		Get-NasuniVolumeReport

	.LINK
		Send-NasuniMailMessage
	#>
	[CmdletBinding(DefaultParameterSetName = 'Default')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[string]$CustomerName = $NmcHostname,

		[string]$OutputFolderPath = $script:NasuniPoshApiDataPath,

		[string]$VolumePath,

		[string]$SubfolderPath,

		[int]$FolderDepth = 0,

		[string[]]$ExcludeFolder = ".nasuni",

		[string[]]$IncludeFolder = "*",

		[string[]]$IncludeVolume = "*",

		[string[]]$ExcludeVolume,

		[string[]]$IncludeShare = "*",

		[string[]]$ExcludeShare,

		[switch]$NoRetry,

		[int]$MaxRetries = 4,

		[int]$RetryDelay = 1000,

		[switch]$IncludePending,

		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last,

		[ValidateSet('CSV', 'XLSX', 'All')]
		[string]$Format = 'CSV',

		[switch]$PassThru,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[switch]$UseSsl,

		[Parameter(ParameterSetName = 'SendByEmail',
			Mandatory = $true)]
		[string]$SmtpFromAddress,

		[Parameter(ParameterSetName = 'SendByEmail',
			Mandatory = $true)]
		[string[]]$SmtpToAddress,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[string[]]$SmtpCcAddress,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[string[]]$SmtpBccAddress,

		[Parameter(ParameterSetName = 'SendByEmail',
			Mandatory = $true)]
		[string]$SmtpServer,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[int]$SmtpPort = 0,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[string]$SmtpUserName,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[string]$SmtpPassword,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[string]$MailSubject,

		[Parameter(ParameterSetName = 'SendByEmail')]
		[ValidateRange(0, [int]::MaxValue)]
		[int]$MaxAttachmentSizeMB = 25
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	try {
		$ExportStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

		Assert-NasuniPoshApiDataPath

		$DateStamp = Get-Date -UFormat $script:ModuleConstants.DateUFormat

		#region Resolve output paths
		$OutputFolderPath = Resolve-FolderPath -Path $OutputFolderPath

		if ($PSBoundParameters.ContainsKey('VolumePath')) {
			$VolBase = [System.IO.Path]::ChangeExtension(
				$VolumePath, $null
			).TrimEnd('.')

			if ($Format -eq 'CSV' -or $Format -eq 'All') {
				$VolumeOutputCsvPath = Resolve-ExportPath `
					-Path "$VolBase.csv" `
					-RequiredExtension '.csv'
			}
			if ($Format -eq 'XLSX' -or $Format -eq 'All') {
				$VolumeOutputXlPath = Resolve-ExportPath `
					-Path "$VolBase.xlsx" `
					-RequiredExtension '.xlsx'
			}
		} else {
			$VolName = "NVR_Volumes_${CustomerName}_${DateStamp}"
			if ($Format -eq 'CSV' -or $Format -eq 'All') {
				$VolumeOutputCsvPath = Join-Path `
					$OutputFolderPath "$VolName.csv"
			}
			if ($Format -eq 'XLSX' -or $Format -eq 'All') {
				$VolumeOutputXlPath = Join-Path `
					$OutputFolderPath "$VolName.xlsx"
			}
		}

		if ($PSBoundParameters.ContainsKey('SubfolderPath')) {
			$SubBase = [System.IO.Path]::ChangeExtension(
				$SubfolderPath, $null
			).TrimEnd('.')

			if ($Format -eq 'CSV' -or $Format -eq 'All') {
				$SubfolderOutputCsvPath = Resolve-ExportPath `
					-Path "$SubBase.csv" `
					-RequiredExtension '.csv'
			}
			if ($Format -eq 'XLSX' -or $Format -eq 'All') {
				$SubfolderOutputXlPath = Resolve-ExportPath `
					-Path "$SubBase.xlsx" `
					-RequiredExtension '.xlsx'
			}
		} else {
			$SubName = "NVR_Subfolders_${CustomerName}_${DateStamp}"
			if ($Format -eq 'CSV' -or $Format -eq 'All') {
				$SubfolderOutputCsvPath = Join-Path `
					$OutputFolderPath "$SubName.csv"
			}
			if ($Format -eq 'XLSX' -or $Format -eq 'All') {
				$SubfolderOutputXlPath = Join-Path `
					$OutputFolderPath "$SubName.xlsx"
			}
		}

		if ($VolumeOutputCsvPath) {
			Write-Verbose "Volume CSV target:    $VolumeOutputCsvPath"
		}
		if ($VolumeOutputXlPath) {
			Write-Verbose "Volume XLSX target:   $VolumeOutputXlPath"
		}
		if ($SubfolderOutputCsvPath) {
			Write-Verbose "Subfolder CSV target: $SubfolderOutputCsvPath"
		}
		if ($SubfolderOutputXlPath) {
			Write-Verbose "Subfolder XLSX target: $SubfolderOutputXlPath"
		}
		#endregion Resolve output paths

		#region Resolve SMTP credentials early
		if ($PSCmdlet.ParameterSetName -eq 'SendByEmail' -and
			$UseSsl -and -not $SmtpPassword) {
			if (-not $SmtpUserName) { $SmtpUserName = $SmtpFromAddress }
			$SmtpCreds = Get-Password -SavePassword `
				-UserName $SmtpUserName `
				-ApplicationName "SMTP"
			if ($SmtpCreds) {
				$SmtpUserName = $SmtpCreds.UserName
				$SmtpPassword = Resolve-PasswordString `
					-UserName $SmtpUserName -ApplicationName "SMTP"
			}
		}
		#endregion Resolve SMTP credentials early

		#region Gather report data
		$GetParams = @{
			UserName       = $UserName
			Password       = $Password
			NmcHostname    = $NmcHostname
			FolderDepth    = $FolderDepth
			ExcludeFolder  = $ExcludeFolder
			IncludeFolder  = $IncludeFolder
			IncludeVolume  = $IncludeVolume
			IncludeShare   = $IncludeShare
			NoRetry        = $NoRetry
			MaxRetries     = $MaxRetries
			RetryDelay     = $RetryDelay
			IncludePending = $IncludePending
			PageSize       = $PageSize
			ErrorAction    = 'Stop'
		}
		if ($First) { $GetParams['First'] = $First }
		if ($Last)  { $GetParams['Last']  = $Last }
		if ($ExcludeVolume) { $GetParams['ExcludeVolume'] = $ExcludeVolume }
		if ($ExcludeShare) { $GetParams['ExcludeShare'] = $ExcludeShare }

		$Report = Get-NasuniVolumeReport @GetParams |
			Sort-Object "Volume Name"

		$VolumeReport = [System.Collections.Generic.List[PSCustomObject]]@()
		$SubfolderReport = [System.Collections.Generic.List[PSCustomObject]]@()

		foreach ($Item in $Report) {
			if ($Item.PSTypeNames -contains "NasuniVolumeReport") {
				$null = $VolumeReport.Add($Item)
			} elseif ($Item.PSTypeNames -contains "NasuniSubFolderReport") {
				$null = $SubfolderReport.Add($Item)
			} else {
				Write-Warning (
					"Received an unexpected object type " +
					"from Get-NasuniVolumeReport. Discarding."
				)
			}
		}

		$SubfolderReport = $SubfolderReport |
			Sort-Object "Volume Name", Path
		#endregion Gather report data

		if (-not $VolumeReport -and -not $SubfolderReport) {
			Write-Warning "No report data was collected."
			return
		}

		Write-HostMessage (
			"Collected $($VolumeReport.Count) volume report(s) " +
			"and $($SubfolderReport.Count) subfolder report(s)."
		) -Tags 'NasuniVolumeReport'

		if ($PassThru) {
			Write-Output $VolumeReport
			Write-Output $SubfolderReport
		}

		$Attachments = New-Object System.Collections.Generic.List[string]

		#region CSV export
		if ($Format -eq 'CSV' -or $Format -eq 'All') {
			if ($VolumeReport) {
				$VolumeReport |
					Export-Csv -NoTypeInformation `
						-Path $VolumeOutputCsvPath
				$null = $Attachments.Add($VolumeOutputCsvPath)
				Write-HostMessage (
					"Volume CSV exported to: $VolumeOutputCsvPath"
				) -Tags 'ExportResult'
			}

			if ($SubfolderReport) {
				$SubfolderReport |
					Export-Csv -NoTypeInformation `
						-Path $SubfolderOutputCsvPath
				$null = $Attachments.Add($SubfolderOutputCsvPath)
				Write-HostMessage (
					"Subfolder CSV exported to: " +
					$SubfolderOutputCsvPath
				) -Tags 'ExportResult'
			}
		}
		#endregion CSV export

		#region XLSX export
		if ($Format -eq 'XLSX' -or $Format -eq 'All') {
			if (-not (Get-Module -ListAvailable -Name ImportExcel)) {
				Write-Warning (
					"ImportExcel module is not installed. " +
					"Excel export skipped. Run " +
					"Install-ExcelModule to install it, " +
					"or manually: Install-Module ImportExcel " +
					"-Scope CurrentUser"
				)
			} else {
				if ($VolumeReport) {
					$ExcelResult = Export-AsExcel `
						-InputObject $VolumeReport `
						-Path $VolumeOutputXlPath `
						-WorksheetName "Nasuni Volume Report"
					if ($ExcelResult) {
						$null = $Attachments.Add($VolumeOutputXlPath)
					}
				}

				if ($SubfolderReport) {
					$ExcelResult = Export-AsExcel `
						-InputObject $SubfolderReport `
						-Path $SubfolderOutputXlPath `
						-WorksheetName "Nasuni Subfolder Report"
					if ($ExcelResult) {
						$null = $Attachments.Add(
							$SubfolderOutputXlPath
						)
					}
				}
			}
		}
		#endregion XLSX export

		if (-not $PassThru) {
			Write-Output $Attachments
		}

		#region Send email
		if ($PSCmdlet.ParameterSetName -eq "SendByEmail") {
			try {
				$ExportStopwatch.Stop()
				$GenericSubject =
					"Nasuni Volume Report for $CustomerName"
				if ($MailSubject) {
					$Subject = $MailSubject
				} else {
					$Subject = $GenericSubject
				}

				$BodyFilters = [ordered]@{}
				if ($CustomerName -ne $NmcHostname) {
					$BodyFilters['Customer'] = $CustomerName
				}

				$CountParts = @("$($VolumeReport.Count) volumes")
				if ($SubfolderReport.Count -gt 0) {
					$CountParts += "$($SubfolderReport.Count) subfolders"
				}

				$Body = New-ExportMailBody `
					-ReportTitle "Nasuni Volume Report" `
					-NmcHostname $NmcHostname `
					-RecordCount ($CountParts -join ', ') `
					-ElapsedTime $ExportStopwatch.Elapsed `
					-Filters $BodyFilters `
					-Format $Format

				$MailParameters = @{
					From       = $SmtpFromAddress
					To         = $SmtpToAddress
					Subject    = $Subject
					Body       = $Body
					BodyAsHtml = $true
					SmtpServer = $SmtpServer
					Port       = $SmtpPort
					UseSsl     = $UseSsl
					UserName   = $SmtpUserName
					Password   = $SmtpPassword
				}

				if ($Attachments.Count -gt 0) {
					$MailParameters.AttachmentPath = $Attachments
				}

				if ($SmtpCcAddress) {
					$MailParameters.Cc = $SmtpCcAddress
				}
				if ($SmtpBccAddress) {
					$MailParameters.Bcc = $SmtpBccAddress
				}

				$MailParameters.MaxAttachmentSizeMB =
					$MaxAttachmentSizeMB

				Send-NasuniMailMessage @MailParameters
			} catch {
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"Email send failed: $($_.Exception.Message)"
				)
				$MailError = Format-ErrorMessage `
					-Action "Send volume report email" `
					-Context @{
						nmc  = $NmcHostname
						smtp = $SmtpServer
					} `
					-Exception $_
				Write-Error $MailError
			} finally {
				if ($SmtpPassword) {
					Clear-Variable -Name SmtpPassword
				}
			}
		}
		#endregion Send email
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Export volume report" `
			-Context @{
				nmc      = $NmcHostname
				customer = $CustomerName
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
