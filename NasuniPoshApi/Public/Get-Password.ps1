function Get-Password {
	<#
	.SYNOPSIS
		Retrieves or prompts for user credentials with optional
		secure caching.

	.DESCRIPTION
		Handles credential management for Nasuni API operations.
		The function first checks for cached credentials stored as
		DPAPI-encrypted key files. If no cached credentials are
		found (or caching is bypassed with -NoCache), the user is
		prompted via Get-Credential. An optional test scriptblock
		can validate the credentials before they are accepted.
		When -SavePassword is specified, the credentials are
		persisted to a machine- and user-specific key file so
		subsequent calls can retrieve them without prompting.

	.PARAMETER UserName
		The user name to retrieve or prompt credentials for.

	.PARAMETER ApplicationName
		A logical application name used to namespace cached
		credentials. Defaults to "Default".

	.PARAMETER TestScriptBlock
		An optional scriptblock executed after each credential
		prompt. The prompt loop repeats until this scriptblock
		returns $true. When omitted, credentials are accepted
		on the first attempt.

	.PARAMETER NoCache
		When specified, bypasses any cached credentials and
		forces a prompt.

	.PARAMETER SavePassword
		When specified, persists the entered credentials to a
		DPAPI-encrypted key file for future retrieval.

	.EXAMPLE
		Get-Password -UserName "admin" `
			-ApplicationName "NasuniPoshApi" -SavePassword

		Prompts for credentials (if not cached), saves them,
		and returns a PSObject with UserName and Password
		(SecureString) properties.

	.OUTPUTS
		PSObject with UserName and Password properties.

	.NOTES
		Credentials are encrypted using DPAPI and stored as
		.key files in the module data path. They are machine-
		and user-specific.

	.LINK
		Remove-Password
	.LINK
		Set-Password
	#>
	[CmdletBinding(DefaultParameterSetName = 'Default')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$ApplicationName = "Default",

		[scriptblock]$TestScriptBlock,

		[switch]$NoCache,

		[Parameter(ParameterSetName = 'SavePassword')]
		[switch]$SavePassword
	)

	try {
		$KeyHashInput =
			"$UserName\$ApplicationName\" +
			"$ENV:COMPUTERNAME\$ENV:USERNAME"
		$KeyPath =
			"$NasuniPoshApiDataPath\" +
			"$($KeyHashInput.ToLower().GetHashCode()).key"
		$KeyExists = Test-Path $KeyPath

		if ($UserName -and $KeyExists -and -not $NoCache) {
			Write-Debug (
				"Using cached credentials for " +
				"'$ApplicationName' user '$UserName'."
			)
			$Password =
				Get-Content $KeyPath | ConvertTo-SecureString

			$Output = New-Object PSObject -Property @{
				UserName = $UserName
				Password = $Password
			}

			Write-Output $Output
			return
		}

		if (-not $TestScriptBlock) {
			$TestScriptBlock = [scriptblock]{ $true }
		}

		do {
			$Credential = Get-Credential `
				-UserName $UserName `
				-Message "Credentials for Application: $ApplicationName"
			if (-not $Credential) {
				return $null
			}
		}
		until (Invoke-Command -ScriptBlock $TestScriptBlock)

		$UserName = $Credential.UserName
		$Password = $Credential.Password

		if ($Password -and $SavePassword) {
			Write-Debug (
				"Saving password for " +
				"'$ApplicationName' user '$UserName'."
			)
			$KeyHashInput =
				"$UserName\$ApplicationName\" +
				"$ENV:COMPUTERNAME\$ENV:USERNAME"
			$KeyPath =
				"$NasuniPoshApiDataPath\" +
				"$($KeyHashInput.ToLower().GetHashCode()).key"
			$Password |
				ConvertFrom-SecureString |
				Out-File $KeyPath -Force
		}

		$Output = New-Object PSObject -Property @{
			UserName = $UserName
			Password = $Password
		}

		Write-Output $Output
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get password" `
			-Context @{
				user = $UserName
				app  = $ApplicationName
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
