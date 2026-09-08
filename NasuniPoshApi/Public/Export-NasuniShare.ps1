function Export-NasuniShare {
	<#
	.SYNOPSIS
		Exports Nasuni share information to CSV, XLSX, or both
		formats and optionally sends the results by e-mail.

	.DESCRIPTION
		Calls Get-NasuniShare internally to gather CIFS/SMB share
		information from a Nasuni Management Console (NMC). The
		results are saved to CSV, XLSX, or both, depending on the
		-Format parameter. By default the exported file path(s)
		are sent down the pipeline; use -PassThru to send the
		collected objects instead.

	.PARAMETER UserName
		NMC API username. Supply this parameter to enable password
		caching for unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead.

	.PARAMETER NmcHostname
		The NMC hostname or IP address.

	.PARAMETER VolumeGuid
		Optional. The GUID of a Nasuni volume to filter shares.

	.PARAMETER FilerSerialNumber
		Optional. Serial number of a Nasuni Edge Appliance to
		filter shares.

	.PARAMETER Id
		Optional. The numeric ID of a specific share.

	.PARAMETER Format
		The output file format. Valid values are CSV, XLSX, and
		All. Defaults to CSV. XLSX requires the ImportExcel
		module.

	.PARAMETER CsvPath
		The path and filename for the exported CSV file. Defaults
		to a timestamped file in the module data path folder.
		Relative paths and bare filenames are resolved against
		the current directory. If no file extension is provided,
		.csv is appended automatically. A non-.csv extension is
		changed to .csv with a warning. Parent directories are
		created as needed. Alias: Path.

	.PARAMETER ExcelPath
		The path and filename for the exported XLSX file. Defaults
		to a timestamped file in the module data path folder.
		Relative paths and bare filenames are resolved against
		the current directory. If no file extension is provided,
		.xlsx is appended automatically. A non-.xlsx extension is
		changed to .xlsx with a warning. Parent directories are
		created as needed.

	.PARAMETER SelectFields
		A list of property names to include in the output.
		Defaults to all fields ("*").

	.PARAMETER PageSize
		Number of items per API page. When omitted or 0, the
		API chooses its default page size. Alias: -Limit.

	.PARAMETER First
		Return only the first N items from the API. Stops
		pagination early for efficiency.

	.PARAMETER Last
		Return only the last N items from the API. Calculates
		the correct offset to avoid fetching the full dataset.

	.PARAMETER PassThru
		When specified, sends the collected share objects down the
		pipeline instead of the exported file path(s).

	.PARAMETER UseSsl
		Use STARTTLS when sending mail. Required for Office 365
		and most modern providers. When specified, SMTP
		credentials are resolved from -SmtpUserName/-SmtpPassword
		or from cached credentials (Get-Password -ApplicationName
		"SMTP").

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
		The port number for SMTP. When omitted, the port is chosen
		automatically: 587 when -UseSsl is specified, 25 otherwise.

	.PARAMETER SmtpUserName
		The username for SMTP authentication. When omitted with
		-UseSsl, the From address is used as the default username
		for credential caching.

	.PARAMETER SmtpPassword
		The password for SMTP authentication. It is recommended
		you omit this parameter so that cached credentials are
		used or you are prompted via Get-Password.

	.PARAMETER MailSubject
		The subject line for the e-mail. Defaults to a string
		that includes the NMC hostname.

	.PARAMETER MaxAttachmentSizeMB
		Maximum total attachment size in megabytes. When the
		combined size of all files exceeds this limit, the
		message is not sent and a warning is written. Set to
		0 to disable the check. Defaults to 25 MB.

	.EXAMPLE
		Export-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin

		Exports all share information to a timestamped CSV file.

	.EXAMPLE
		Export-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin -Format All

		Exports all share information to both CSV and XLSX files.

	.EXAMPLE
		Export-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin -PassThru `
			-VolumeGuid 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'

		Exports shares for a specific volume and passes the
		share objects down the pipeline.

	.OUTPUTS
		System.String
		The path(s) to the exported file(s) (default behavior).

		System.Object[]
		The collected share objects when -PassThru is specified.

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number
		match API property names for pipeline binding.

	.LINK
		Get-NasuniShare
	#>
	[CmdletBinding(DefaultParameterSetName = 'Default')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[int]$Id,

		[ValidateSet('CSV', 'XLSX', 'All')]
		[string]$Format = 'CSV',

		[Alias('Path')]
		[Parameter(Position = 4)]
		[string]$CsvPath = (
			"$script:NasuniPoshApiDataPath\" +
			"Export-NasuniShare_" +
			"$(Get-Date -UFormat $script:ModuleConstants.DateUFormat).csv"
		),

		[string]$ExcelPath = (
			"$script:NasuniPoshApiDataPath\" +
			"Export-NasuniShare_" +
			"$(Get-Date -UFormat $script:ModuleConstants.DateUFormat).xlsx"
		),

		$SelectFields = "*",

		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last,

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
		Assert-PoshApiDataPath

		if ($Format -eq 'CSV' -or $Format -eq 'All') {
			$CsvPath = Resolve-ExportPath `
				-Path $CsvPath -RequiredExtension '.csv'
		}
		if ($Format -eq 'XLSX' -or $Format -eq 'All') {
			$ExcelPath = Resolve-ExportPath `
				-Path $ExcelPath -RequiredExtension '.xlsx'
		}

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

		$Parameters = @{
			UserName     = $UserName
			Password     = $Password
			NmcHostname  = $NmcHostname
			SelectFields = $SelectFields
			ErrorAction  = 'Stop'
			PageSize     = $PageSize
		}

		if ($First) { $Parameters['First'] = $First }
		if ($Last)  { $Parameters['Last']  = $Last }

		if ($VolumeGuid) {
			$Parameters['VolumeGuid'] = $VolumeGuid
		}
		if ($FilerSerialNumber) {
			$Parameters['FilerSerialNumber'] = $FilerSerialNumber
		}
		if ($Id) {
			$Parameters['Id'] = $Id
		}

		$ShareInfo = Get-NasuniShare @Parameters

		if (-not $ShareInfo) {
			return
		}

		if ($PassThru) {
			Write-Output $ShareInfo
		}

		$ExportData = $ShareInfo | ConvertTo-FlatExportObject `
			-ExpandProperties @('auth') `
			-PriorityFields @(
				'name', 'filer_description', 'path', 'comment',
				'volume_guid', 'filer_serial_number', 'id',
				'readonly', 'browseable'
			)

		$Attachments = New-Object System.Collections.Generic.List[string]

		if ($Format -eq 'CSV' -or $Format -eq 'All') {
			$ExportData | Export-Csv -NoTypeInformation $CsvPath
			Write-HostMessage "Share CSV exported to: $CsvPath" -Tags 'ExportResult'
			$null = $Attachments.Add($CsvPath)
		}

		if ($Format -eq 'XLSX' -or $Format -eq 'All') {
			$ExcelResult = Export-AsExcel `
				-InputObject $ExportData `
				-Path $ExcelPath `
				-WorksheetName "Nasuni Share Export"
			if ($ExcelResult) {
				$null = $Attachments.Add($ExcelPath)
			}
		}

		if (-not $PassThru) {
			Write-Output $Attachments
		}

		if ($PSCmdlet.ParameterSetName -eq "SendByEmail") {
			try {
				$ExportStopwatch.Stop()
				$GenericSubject =
					"Nasuni Share Export for NMC Host: $NmcHostname"
				if ($MailSubject) {
					$Subject = $MailSubject
				} else {
					$Subject = $GenericSubject
				}

				$BodyFilters = [ordered]@{}
				if ($VolumeGuid) {
					$VolLookup = Get-NasuniVolume `
						-UserName $UserName -Password $Password `
						-NmcHostname $NmcHostname `
						-VolumeGuid $VolumeGuid `
						-ErrorAction SilentlyContinue
					$BodyFilters['Volume'] = if ($VolLookup.name) {
						$VolLookup.name
					} else { $VolumeGuid }
				}
				if ($FilerSerialNumber) {
					$FilerLookup = Get-FilerLookup `
						-NmcHostname $NmcHostname `
						-UserName $UserName -Password $Password
					$FilerDesc = $FilerLookup[$FilerSerialNumber].description
					$BodyFilters['Filer'] = if ($FilerDesc) {
						$FilerDesc
					} else { $FilerSerialNumber }
				}
				if ($Id) {
					$BodyFilters['Share ID'] = $Id
				}

				$Body = New-ExportMailBody `
					-ReportTitle "Nasuni Share Export" `
					-NmcHostname $NmcHostname `
					-RecordCount "$(@($ShareInfo).Count)" `
					-ElapsedTime $ExportStopwatch.Elapsed `
					-Filters $BodyFilters `
					-Format $Format

				$MailParameters = @{
					From           = $SmtpFromAddress
					To             = $SmtpToAddress
					Subject        = $Subject
					Body           = $Body
					BodyAsHtml     = $true
					AttachmentPath = $Attachments
					SmtpServer     = $SmtpServer
					Port           = $SmtpPort
					UseSsl         = $UseSsl
					UserName       = $SmtpUserName
					Password       = $SmtpPassword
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
					-Action "Send share export email" `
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
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Export share" `
			-Context @{
				nmc  = $NmcHostname
				path = $CsvPath
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
