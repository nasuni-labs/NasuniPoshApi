function New-NasuniEncryptionKey {
	<#
	.SYNOPSIS
		Uploads an encryption key to an Edge Appliance.

	.DESCRIPTION
		Uploads armored GPG key text. The text is sent as a file.
		A passphrase is sent only when you pass one. Text
		without a PGP armor line is rejected. Neither value
		is returned. -PassThru returns $true after the
		appliance accepts the key. It does not return the key.
	.PARAMETER FilerSerialNumber
		Edge Appliance that stores the key.

	.PARAMETER KeyFile
		Armored GPG key text. Export it with gpg --armor.
		A file path or a binary .gpg file is rejected.

	.PARAMETER Passphrase
		Passphrase for the key file, when the file has one.
		Pass it on each upload that needs one. It is not
		saved in the credential cache.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		$Key = Get-Content -Raw -Path C:\keys\filer.asc
		New-NasuniEncryptionKey -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial `
			-KeyFile $Key -PassThru

		Uploads the armored key and returns $true when the
		appliance finishes.

	.EXAMPLE
		Get-NasuniVolumeConnection -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid |
			Select-Object -First 1 |
			New-NasuniEncryptionKey -NmcHostname nmc.example.com `
				-UserName admin -KeyFile $Key -PassThru

		Uploads the key to the first appliance connected to
		that volume. The appliance serial comes from the pipeline.

	.OUTPUTS

		$true when -PassThru is set. The key is not returned.

	.LINK

		Get-NasuniEncryptionKey
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('key_file')]
		[string]$KeyFile,

		# Review: [string] is required. The multipart body
		# carries this passphrase as text. The value is
		# cleared after the request is sent. It is not
		# stored in the DPAPI cache. That cache holds the
		# console sign-in.
		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Passphrase,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru
	)

	begin {
		if (-not $UserName) {
			$Saved = Get-Password -SavePassword `
				-ApplicationName "NasuniPoshApi"
			$UserName = $Saved.UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString `
				-UserName $UserName
		}
	}

	process {
		$Form = $null
		$RestParams = $null
		try {
			if (-not $PSCmdlet.ShouldProcess(
				"Encryption key on NEA $FilerSerialNumber",
				'Upload')) {
				return
			}
			# Key text is re-encoded as UTF-8. Binary .gpg bytes
			# do not survive that, and the NMC can still accept
			# the POST before fingerprint validation fails.
			# Without -Verify that looks like success.
			if ($KeyFile -notmatch '-----BEGIN PGP') {
				throw (
					"KeyFile must be armored key text. Export " +
					"the key with gpg --armor and pass that " +
					"text. A file path or a binary .gpg file " +
					"is not key text."
				)
			}
			# This NMC rejects application/json for this upload
			# (HTTP 415). The key text is a multipart file part.
			$Form = New-EncryptionKeyForm -KeyFile $KeyFile `
				-Passphrase $Passphrase
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/encryption-keys/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Post'
				Body        = $Form.Body
				ContentType = $Form.ContentType
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			$RestParams = $null
			$Form = $null
			$Passphrase = $null
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Upload encryption key"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams
				if ($PassThru -and $SyncResult) {
					Write-Output $true
				}
			}
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Upload encryption key" `
				-Context @{
					nmc = $NmcHostname
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		} finally {
			$RestParams = $null
			$Form = $null
			$Passphrase = $null
		}
	}
}
