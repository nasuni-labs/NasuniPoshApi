function Send-NasuniMailMessage {
	<#
	.SYNOPSIS
		Sends an e-mail message via SMTP with smart defaults for
		modern mail systems.

	.DESCRIPTION
		Sends an e-mail message with optional file attachment via
		SMTP. Provides smart defaults and conveniences beyond the
		built-in Send-MailMessage cmdlet:

		- Automatic port selection (587 for STARTTLS, 25 for
		  plaintext) when -Port is not specified
		- Address normalization: comma/semicolon-separated strings
		  are split automatically into individual addresses
		- Credential resolution via the module's Get-Password
		  caching system (ApplicationName "SMTP")
		- Warnings for insecure configurations, PS 7+ deprecation,
		  and common misconfigurations (e.g. port 25 + UseSsl)

		Used internally by the Export-Nasuni* functions and
		available for direct use from scripts and the pipeline.

	.PARAMETER From
		The sender e-mail address. Mandatory.

	.PARAMETER To
		One or more recipient addresses. Accepts an array of
		strings or a single string containing comma- or semicolon-
		separated addresses (e.g. "a@b.com,c@d.com").

	.PARAMETER Cc
		One or more CC addresses. Same format as -To.

	.PARAMETER Bcc
		One or more BCC addresses. Same format as -To.

	.PARAMETER Subject
		The subject line. Mandatory.

	.PARAMETER Body
		The message body text. Defaults to an empty string.

	.PARAMETER BodyAsHtml
		Indicates the body contains HTML markup.

	.PARAMETER AttachmentPath
		Path(s) to file(s) to attach to the message. Accepts a
		single string or an array of strings.

	.PARAMETER SmtpServer
		The DNS name or IP address of the SMTP server. Mandatory.

	.PARAMETER Port
		The SMTP port number. When 0 (the default), the port is
		chosen automatically: 587 when -UseSsl is specified,
		25 otherwise. Specify a value to override.

	.PARAMETER UseSsl
		Use STARTTLS when connecting to the SMTP server. Required
		for Office 365 and most modern providers. When specified,
		SMTP credentials are resolved automatically from
		-UserName/-Password or from cached credentials
		(Get-Password -ApplicationName "SMTP").

	.PARAMETER UserName
		The username for SMTP authentication. When omitted with
		-UseSsl, the From address is used as the default username
		when resolving cached credentials.

	.PARAMETER Password
		The plain-text password for SMTP authentication. When
		omitted with -UseSsl, cached credentials are resolved
		via Get-Password -ApplicationName "SMTP".

	.PARAMETER MaxAttachmentSizeMB
		Maximum total attachment size in megabytes. When the
		combined size of all files in -AttachmentPath exceeds
		this limit, the message is not sent and a warning is
		written. Set to 0 to disable the check. Defaults to
		25 MB, which matches the attachment limit for
		Office 365 and most major providers.

	.PARAMETER PassThru
		When specified, returns a PSCustomObject with send
		details: From, To, Subject, SmtpServer, Port, UseSsl,
		SentAt, Attachments, Success, and Error.

	.EXAMPLE
		Send-NasuniMailMessage -From admin@example.com `
			-To ops@example.com `
			-Subject "Nasuni Volume Report" `
			-Body "See attached." `
			-AttachmentPath C:\Reports\report.csv `
			-SmtpServer smtp.office365.com -UseSsl

		Sends a report via Office 365 SMTP (port auto-selects
		587). Credentials are resolved from cache or prompted.

	.EXAMPLE
		Send-NasuniMailMessage -From noreply@example.com `
			-To "admin@example.com,ops@example.com" `
			-Subject "Test" -Body "Hello" `
			-SmtpServer relay.example.com

		Sends via a legacy plaintext SMTP relay on port 25.
		Comma-separated addresses are split automatically.

	.EXAMPLE
		Send-NasuniMailMessage -From admin@example.com `
			-To ops@example.com `
			-Cc "manager@example.com;director@example.com" `
			-Subject "Report" `
			-SmtpServer smtp.office365.com -UseSsl `
			-Port 587 -UserName admin@example.com `
			-Password "secret"

		Sends with explicit credentials, CC recipients, and
		port override.

	.OUTPUTS
		None
		By default, no output is produced. Success is silent;
		failure is reported via Write-Error (check $? or use
		-ErrorAction Stop with try/catch).

		PSCustomObject
		When -PassThru is specified, returns an object with
		From, To, Subject, SmtpServer, Port, UseSsl, SentAt,
		Attachments, Success, and Error properties.

	.LINK
		Export-NasuniShare

	.LINK
		Export-NasuniVolume

	.LINK
		Export-NasuniFiler

	.LINK
		Get-Password
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$From,

		[Parameter(Mandatory = $true)]
		[string[]]$To,

		[string[]]$Cc,

		[string[]]$Bcc,

		[Parameter(Mandatory = $true)]
		[string]$Subject,

		[string]$Body = '',

		[switch]$BodyAsHtml,

		[string[]]$AttachmentPath,

		[Parameter(Mandatory = $true)]
		[string]$SmtpServer,

		[int]$Port = 0,

		[switch]$UseSsl,

		[string]$UserName,

		[string]$Password,

		[ValidateRange(0, [int]::MaxValue)]
		[int]$MaxAttachmentSizeMB = 25,

		[switch]$PassThru
	)

	# --- Address normalization --------------------------------
	# Split comma/semicolon-delimited strings so callers can pass
	# "a@b.com,c@d.com" or "a@b.com; c@d.com" as a single value.
	$To = $To |
		ForEach-Object { $_ -split '[,;]' } |
		ForEach-Object { $_.Trim() } |
		Where-Object  { $_ -ne '' }

	if ($Cc) {
		$Cc = $Cc |
			ForEach-Object { $_ -split '[,;]' } |
			ForEach-Object { $_.Trim() } |
			Where-Object  { $_ -ne '' }
	}

	if ($Bcc) {
		$Bcc = $Bcc |
			ForEach-Object { $_ -split '[,;]' } |
			ForEach-Object { $_.Trim() } |
			Where-Object  { $_ -ne '' }
	}

	# --- Port resolution --------------------------------------
	if ($Port -eq 0) {
		if ($UseSsl) { $Port = 587 } else { $Port = 25 }
		Write-Verbose "SMTP port defaulted to $Port."
	}

	# --- Warnings --------------------------------------------
	if ($PSVersionTable.PSVersion.Major -ge 7) {
		Write-Warning (
			"Send-MailMessage is marked obsolete in " +
			"PowerShell 7+. Messages will still be sent " +
			"but may emit a deprecation warning."
		)
	}

	if (-not $UseSsl) {
		Write-Warning (
			"Email will be sent without TLS encryption. " +
			"Use -UseSsl for secure transmission."
		)
	}

	if ($UseSsl -and $Port -eq 25) {
		Write-Warning (
			"Port 25 is typically used for unencrypted " +
			"SMTP relay. Most providers (including " +
			"Office 365) use port 587 with STARTTLS."
		)
	}

	# --- Attachment size check --------------------------------
	if ($AttachmentPath -and $MaxAttachmentSizeMB -gt 0) {
		$TotalBytes = 0
		$FileSizes = @()
		foreach ($FilePath in $AttachmentPath) {
			if (Test-Path -LiteralPath $FilePath) {
				$FileInfo = Get-Item -LiteralPath $FilePath
				$TotalBytes += $FileInfo.Length
				$SizeMB = [math]::Round(
					$FileInfo.Length / 1MB, 2
				)
				$FileSizes += "$($FileInfo.Name) ($SizeMB MB)"
			}
		}

		$TotalMB = [math]::Round($TotalBytes / 1MB, 2)
		if ($TotalMB -gt $MaxAttachmentSizeMB) {
			$ErrorMsg = (
				"Total attachment size ($TotalMB MB) exceeds " +
				"the $MaxAttachmentSizeMB MB limit. " +
				"Files: $($FileSizes -join ', '). " +
				"Use -MaxAttachmentSizeMB to raise the limit " +
				"or set it to 0 to disable the check."
			)
			Write-Warning $ErrorMsg

			if ($PassThru) {
				return [PSCustomObject]@{
					From        = $From
					To          = $To
					Subject     = $Subject
					SmtpServer  = $SmtpServer
					Port        = $Port
					UseSsl      = [bool]$UseSsl
					SentAt      = $null
					Attachments = $AttachmentPath
					Success     = $false
					Error       = $ErrorMsg
				}
			}
			return
		}

		Write-Verbose (
			"Attachment size: $TotalMB MB of " +
			"$MaxAttachmentSizeMB MB limit."
		)
	}

	# --- Credential resolution --------------------------------
	$Credential = $null

	if ($Password) {
		$SecurePassword = ConvertTo-SecureString `
			$Password -AsPlainText -Force
		Clear-Variable -Name Password
		if (-not $UserName) { $UserName = $From }
		$Credential = New-Object `
			System.Management.Automation.PSCredential(
				$UserName, $SecurePassword)
	} elseif ($UseSsl) {
		if (-not $UserName) { $UserName = $From }
		$SmtpCreds = Get-Password -SavePassword `
			-UserName $UserName `
			-ApplicationName "SMTP"
		if ($SmtpCreds) {
			$UserName   = $SmtpCreds.UserName
			$Credential = New-Object `
				System.Management.Automation.PSCredential(
					$UserName, $SmtpCreds.Password)
		}
	}

	if ($UseSsl -and (-not $Credential)) {
		$ErrorMsg = (
			"Unable to send secure email: no SMTP " +
			"credentials available. Provide " +
			"-UserName and -Password, or cache " +
			"credentials with Get-Password " +
			"-ApplicationName SMTP."
		)
		Write-Warning $ErrorMsg

		if ($PassThru) {
			return [PSCustomObject]@{
				From       = $From
				To         = $To
				Subject    = $Subject
				SmtpServer = $SmtpServer
				Port       = $Port
				UseSsl     = [bool]$UseSsl
				SentAt     = $null
				Attachments = $AttachmentPath
				Success    = $false
				Error      = $ErrorMsg
			}
		}
		return
	}

	# --- Build Send-MailMessage parameters --------------------
	$MailParams = @{
		From       = $From
		To         = $To
		Subject    = $Subject
		Body       = $Body
		SmtpServer = $SmtpServer
		Port       = $Port
	}

	if ($BodyAsHtml)    { $MailParams.BodyAsHtml  = $true }
	if ($UseSsl)        { $MailParams.UseSsl      = $true }
	if ($Credential)    { $MailParams.Credential  = $Credential }
	if ($AttachmentPath) { $MailParams.Attachments = $AttachmentPath }
	if ($Cc)            { $MailParams.Cc          = $Cc }
	if ($Bcc)           { $MailParams.Bcc         = $Bcc }

	Write-Verbose (
		"Sending email to " +
		"$($To -join ', ')..."
	)

	try {
		Send-MailMessage @MailParams -ErrorAction Stop

		Write-HostMessage (
			"Email sent successfully to " +
			"$($To -join ', ') via $SmtpServer`:$Port."
		) -Tags 'MailMessage'

		if ($PassThru) {
			[PSCustomObject]@{
				From       = $From
				To         = $To
				Subject    = $Subject
				SmtpServer = $SmtpServer
				Port       = $Port
				UseSsl     = [bool]$UseSsl
				SentAt     = [datetime]::Now
				Attachments = $AttachmentPath
				Success    = $true
				Error      = $null
			}
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMsg = Format-ErrorMessage `
			-Action "Send email" `
			-Context @{ host = "$SmtpServer`:$Port" } `
			-Exception $_
		Write-Error $ErrorMsg

		if ($PassThru) {
			[PSCustomObject]@{
				From       = $From
				To         = $To
				Subject    = $Subject
				SmtpServer = $SmtpServer
				Port       = $Port
				UseSsl     = [bool]$UseSsl
				SentAt     = $null
				Attachments = $AttachmentPath
				Success    = $false
				Error      = $ErrorMsg
			}
		}
	}
}
