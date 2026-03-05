function Export-NasuniGlobalFileLock {
	<#
	.SYNOPSIS
		Exports Global File Lock (GFL) status to CSV, XLSX, or
		both formats and optionally sends the results by e-mail.

	.DESCRIPTION
		Calls Get-NasuniGlobalFileLock internally for each
		specified folder path to gather GFL status information.
		The results are saved to CSV, XLSX, or both, depending on
		the -Format parameter. By default the exported file
		path(s) are sent down the pipeline; use -PassThru to send
		the collected objects instead.

	.PARAMETER UserName
		NMC API username. Supply this parameter to enable password
		caching for unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead.

	.PARAMETER NmcHostname
		The NMC hostname or IP address.

	.PARAMETER VolumeGuid
		The GUID of the Nasuni volume containing the paths.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER FolderPath
		One or more folder paths relative to the volume root.
		Accepts pipeline input.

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

	.PARAMETER PassThru
		When specified, sends the collected GFL objects down the
		pipeline instead of the exported file path(s).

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
		Export-NasuniGlobalFileLock `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-FolderPath '/Data', '/Projects'

		Exports GFL status for the /Data and /Projects folders
		to a timestamped CSV.

	.EXAMPLE
		Export-NasuniGlobalFileLock `
			-NmcHostname nmc.example.com -UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-FolderPath '/Data' -Format All -PassThru

		Exports to CSV and XLSX and returns the GFL objects.

	.OUTPUTS
		System.String
		The path(s) to the exported file(s) (default behavior).

		System.Object[]
		The collected GFL objects when -PassThru is specified.

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number
		match API property names for pipeline binding.

	.LINK
		Get-NasuniGlobalFileLock
	#>
	[CmdletBinding(DefaultParameterSetName = 'Default')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true,
			ValueFromPipeline = $true)]
		[Alias('path')]
		[string[]]$FolderPath,

		[ValidateSet('CSV', 'XLSX', 'All')]
		[string]$Format = 'CSV',

		[Parameter(Position = 4)]
		[string]$CsvPath = (
			"$script:NasuniPoshApiDataPath\" +
			"Export-NasuniGlobalFileLock_" +
			"$(Get-Date -UFormat $script:ModuleConstants.DateUFormat).csv"
		),

		[string]$ExcelPath = (
			"$script:NasuniPoshApiDataPath\" +
			"Export-NasuniGlobalFileLock_" +
			"$(Get-Date -UFormat $script:ModuleConstants.DateUFormat).xlsx"
		),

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

		$GflResults =
			New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($SinglePath in $FolderPath) {
			$GetParams = @{
				UserName          = $UserName
				Password          = $Password
				NmcHostname       = $NmcHostname
				VolumeGuid        = $VolumeGuid
				FilerSerialNumber = $FilerSerialNumber
				FolderPath        = $SinglePath
				ErrorAction       = 'Stop'
			}
			$Result = Get-NasuniGlobalFileLock @GetParams
			if ($Result) {
				$null = $GflResults.Add($Result)
			}
		}

		if (-not $GflResults -or $GflResults.Count -eq 0) {
			return
		}

		if ($PassThru) {
			Write-Output $GflResults
		}

		$Attachments =
			New-Object System.Collections.Generic.List[string]

		if ($Format -eq 'CSV' -or $Format -eq 'All') {
			$GflResults | Export-Csv -NoTypeInformation $CsvPath
			Write-HostMessage (
				"GFL export CSV exported to: $CsvPath"
			) -Tags 'ExportResult'
			$null = $Attachments.Add($CsvPath)
		}

		if ($Format -eq 'XLSX' -or $Format -eq 'All') {
			$ExcelResult = Export-AsExcel `
				-InputObject $GflResults `
				-Path $ExcelPath `
				-WorksheetName "Nasuni Global File Lock"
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
					"Nasuni GFL Report for NMC Host: $NmcHostname"
				if ($MailSubject) {
					$Subject = $MailSubject
				} else {
					$Subject = $GenericSubject
				}

				$BodyFilters = [ordered]@{}
				$VolLookup = Get-NasuniVolume `
					-UserName $UserName -Password $Password `
					-NmcHostname $NmcHostname `
					-VolumeGuid $VolumeGuid `
					-ErrorAction SilentlyContinue
				$BodyFilters['Volume'] = if ($VolLookup.name) {
					$VolLookup.name
				} else { $VolumeGuid }
				$FilerLookup = Get-FilerLookup `
					-NmcHostname $NmcHostname `
					-UserName $UserName -Password $Password
				$FilerDesc = $FilerLookup[$FilerSerialNumber].description
				$BodyFilters['Filer'] = if ($FilerDesc) {
					$FilerDesc
				} else { $FilerSerialNumber }
				$BodyFilters['Paths'] = $FolderPath -join '; '

				$Body = New-ExportMailBody `
					-ReportTitle "Nasuni GFL Report" `
					-NmcHostname $NmcHostname `
					-RecordCount "$($GflResults.Count)" `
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
					-Action "Send GFL export email" `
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
			-Action "Export Global File Lock" `
			-Context @{
				nmc  = $NmcHostname
				path = $CsvPath
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
