function Set-Password {
	<#
	.SYNOPSIS
		Stores a password in the local DPAPI-encrypted cache,
		keyed by username.

	.DESCRIPTION
		Prompts for credentials (or accepts a PSCredential) and
		stores the password in the same machine- and user-specific
		cache Get-Password reads. The cache is keyed by username
		and application name. Use this to pre-cache a password so
		later Get-Password or Nasuni API calls do not prompt.

		If a cached password already exists for the same user and
		application, it is overwritten. Use Remove-Password to
		clear a cached password instead of overwriting.

	.PARAMETER UserName
		Default user name in the Get-Credential prompt when
		-Credential is omitted. After a credential exists
		(prompted or passed), that object's UserName is the
		cache key, even if it differs from this parameter.

	.PARAMETER ApplicationName
		A logical application name used to namespace cached
		credentials. Defaults to "Default". For Nasuni API
		credentials, use "NasuniPoshApi".

	.PARAMETER Credential
		Optional. A PSCredential to store. When specified, no
		prompt is shown. When omitted, the user is prompted via
		Get-Credential.

	.EXAMPLE
		Set-Password -UserName "admin" -ApplicationName "NasuniPoshApi"

		Prompts for the password, then stores it keyed by
		username. Later calls to Get-Password or Nasuni
		functions reuse the cached password without prompting.

	.EXAMPLE
		Set-Password -Credential $Cred -ApplicationName "NasuniPoshApi"

		Stores the password from the supplied PSCredential.
		The cached user name is taken from the credential.

	.OUTPUTS
		None.

	.NOTES
		The .key file stores the DPAPI-encrypted password.
		Username and application name key the file. Files
		are machine- and user-specific.

	.LINK
		Get-Password
	.LINK
		Remove-Password
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$ApplicationName = "Default",

		[Parameter(Position = 3)]
		[PSCredential]$Credential
	)

	try {
		if (-not $Credential) {
			$Credential = Get-Credential `
				-UserName $UserName `
				-Message "Credentials for Application: $ApplicationName"
			if (-not $Credential) {
				return
			}
		}

		if ($UserName -and $Credential.UserName -and
			($UserName.ToLower() -ne
			$Credential.UserName.ToLower())) {
			Write-Verbose (
				"Set-Password: -UserName '$UserName' differs " +
				"from credential user " +
				"'$($Credential.UserName)'. " +
				"Using the credential user as the cache key."
			)
		}

		$UserName = $Credential.UserName
		$Password = $Credential.Password

		if (-not $Password) {
			Write-Verbose (
				"Set-Password: Credential has no password; nothing to store."
			)
			return
		}

		$KeyHashInput =
			"$UserName\$ApplicationName\" +
			"$ENV:COMPUTERNAME\$ENV:USERNAME"
		$KeyPath =
			"$NasuniPoshApiDataPath\" +
			"$($KeyHashInput.ToLower().GetHashCode()).key"
		$KeyExists = Test-Path $KeyPath
		$ShouldProcessAction = if ($KeyExists) {
			"Set (overwrite)"
		} else {
			"Set"
		}
		if (-not $PSCmdlet.ShouldProcess(
			"cached password for user $UserName, app $ApplicationName",
			$ShouldProcessAction)) {
			return
		}

		Assert-PoshApiDataPath

		Write-Verbose (
			"Saving password for " +
			"'$ApplicationName' user '$UserName'."
		)
		$Password |
			ConvertFrom-SecureString |
			Out-File $KeyPath -Force
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Set password" `
			-Context @{
				user = $UserName
				app  = $ApplicationName
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
