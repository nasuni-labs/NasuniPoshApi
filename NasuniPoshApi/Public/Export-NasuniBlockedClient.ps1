function Export-NasuniBlockedClient {
	<#
	.SYNOPSIS
		Exports Nasuni blocked client information to CSV, XLSX, or
		both formats and optionally sends the results by e-mail.

	.DESCRIPTION
		Calls Get-NasuniBlockedClient internally to gather blocked
		client information from a Nasuni Management Console (NMC).
		The results are saved to CSV, XLSX, or both, depending on
		the -Format parameter. By default the exported file
		path(s) are sent down the pipeline; use -PassThru to send
		the collected objects instead.

		Requires Nasuni Edge Appliances (NEAs) on version 9.9+ and NMCs on version
		22.3+.

	.PARAMETER UserName
		NMC API username. Supply this parameter to enable password
		caching for unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead.

	.PARAMETER NmcHostname
		The NMC hostname or IP address.

	.PARAMETER FilerSerialNumber
		Optional. Serial number of a Nasuni Edge Appliance to
		filter blocked clients. When omitted, exports blocked
		clients across all NEAs.

	.PARAMETER Format
		The output file format. Valid values are CSV, XLSX, and
		All. Defaults to CSV. XLSX requires the ImportExcel
		module.

	.PARAMETER CsvPath
		The path and filename for the exported CSV file. Defaults
		to a timestamped file in the module data path folder.

	.PARAMETER ExcelPath
		The path and filename for the exported XLSX file. Defaults
		to a timestamped file in the module data path folder.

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
		When specified, sends the collected blocked client objects
		down the pipeline instead of the exported file path(s).

	.PARAMETER UseSsl
		Use STARTTLS when sending mail.

	.PARAMETER SmtpFromAddress
		The From address for the SMTP message.

	.PARAMETER SmtpToAddress
		One or more recipient addresses.

	.PARAMETER SmtpCcAddress
		One or more CC addresses.

	.PARAMETER SmtpBccAddress
		One or more BCC addresses.

	.PARAMETER SmtpServer
		The DNS name or IP address of the SMTP server.

	.PARAMETER SmtpPort
		The port number for SMTP.

	.PARAMETER SmtpUserName
		The username for SMTP authentication.

	.PARAMETER SmtpPassword
		The password for SMTP authentication.

	.PARAMETER MailSubject
		The subject line for the e-mail.

	.PARAMETER MaxAttachmentSizeMB
		Maximum total attachment size in megabytes. When the
		combined size of all files exceeds this limit, the
		message is not sent and a warning is written. Set to
		0 to disable the check. Defaults to 25 MB.

	.EXAMPLE
		Export-NasuniBlockedClient `
			-NmcHostname nmc.example.com -UserName admin

		Exports all blocked clients to a timestamped CSV.

	.EXAMPLE
		Export-NasuniBlockedClient `
			-NmcHostname nmc.example.com -UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Format All

		Exports blocked clients for a specific NEA to both CSV
		and XLSX.

	.OUTPUTS
		System.String
		The path(s) to the exported file(s) (default behavior).

		System.Object[]
		The collected blocked client objects when -PassThru is
		specified.

	.NOTES
		Snake_case alias filer_serial_number is supported for
		pipeline binding. Requires NEAs v9.9+ and NMC
		v22.3+.

	.LINK
		Get-NasuniBlockedClient
	#>
	[CmdletBinding(DefaultParameterSetName = 'Default')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[ValidateSet('CSV', 'XLSX', 'All')]
		[string]$Format = 'CSV',

		[Alias('Path')]
		[Parameter(Position = 4)]
		[string]$CsvPath = (
			"$script:NasuniPoshApiDataPath\" +
			"Export-NasuniBlockedClient_" +
			"$(Get-Date -UFormat $script:ModuleConstants.DateUFormat).csv"
		),

		[string]$ExcelPath = (
			"$script:NasuniPoshApiDataPath\" +
			"Export-NasuniBlockedClient_" +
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
		Assert-NasuniPoshApiDataPath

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
			if (-not $SmtpUserName) {
				$SmtpUserName = $SmtpFromAddress
			}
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

		if ($FilerSerialNumber) {
			$Parameters['FilerSerialNumber'] = $FilerSerialNumber
		}

		$BlockedClientInfo = Get-NasuniBlockedClient @Parameters

		if (-not $BlockedClientInfo) {
			return
		}

		if ($PassThru) {
			Write-Output $BlockedClientInfo
		}

		$ExportData = $BlockedClientInfo |
			ConvertTo-FlatExportObject -PriorityFields @(
				'ip_address', 'filer_description',
				'filer_serial_number', 'blocked_by_username',
				'blocked_date'
			)

		$Attachments =
			New-Object System.Collections.Generic.List[string]

		if ($Format -eq 'CSV' -or $Format -eq 'All') {
			$ExportData |
				Export-Csv -NoTypeInformation $CsvPath
			Write-HostMessage (
				"Blocked client CSV exported to: $CsvPath"
			) -Tags 'ExportResult'
			$null = $Attachments.Add($CsvPath)
		}

		if ($Format -eq 'XLSX' -or $Format -eq 'All') {
			$ExcelResult = Export-AsExcel `
				-InputObject $ExportData `
				-Path $ExcelPath `
				-WorksheetName "Nasuni Blocked Clients"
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
					"Nasuni Blocked Client Report for NMC Host: " +
					"$NmcHostname"
				if ($MailSubject) {
					$Subject = $MailSubject
				} else {
					$Subject = $GenericSubject
				}

				$BodyFilters = [ordered]@{}
				if ($FilerSerialNumber) {
					$FilerLookup = Get-FilerLookup `
						-NmcHostname $NmcHostname `
						-UserName $UserName -Password $Password
					$FilerDesc = $FilerLookup[$FilerSerialNumber].description
					$BodyFilters['Filer'] = if ($FilerDesc) {
						$FilerDesc
					} else { $FilerSerialNumber }
				}

				$Body = New-ExportMailBody `
					-ReportTitle "Nasuni Blocked Client Report" `
					-NmcHostname $NmcHostname `
					-RecordCount "$(@($BlockedClientInfo).Count)" `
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
					-Action "Send blocked client export email" `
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
			-Action "Export blocked client" `
			-Context @{
				nmc  = $NmcHostname
				path = $CsvPath
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
