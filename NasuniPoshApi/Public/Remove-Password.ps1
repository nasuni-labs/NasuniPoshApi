function Remove-Password {
	<#
	.SYNOPSIS
		Removes a cached password from the local credential store.

	.DESCRIPTION
		Deletes the encrypted credential key file for the specified
		user and application. Credential files are stored in the
		module data path (see Get-NasuniPoshApiDataPath) and
		are secured using DPAPI.

		Use this function when you need to clear stored credentials,
		such as after a password change or to force re-prompting on
		next use.

	.PARAMETER UserName
		The username whose cached password should be removed.

	.PARAMETER ApplicationName
		The application name associated with the cached password.
		Default: "Default". For Nasuni API credentials, use
		"NasuniPoshApi".

	.EXAMPLE
		Remove-Password -UserName "admin" `
			-ApplicationName "NasuniPoshApi"

		Removes the cached Nasuni API password for the "admin"
		user. The next call to Get-Password or any Nasuni function
		will prompt for credentials again.

	.EXAMPLE
		Remove-Password -UserName "admin@example.com" `
			-ApplicationName "NasuniPoshApi"

		Removes cached credentials for a domain account in UPN
		format.

	.LINK
		Get-Password
	.LINK
		Set-Password
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$ApplicationName = "Default"
	)

	try {
		$KeyHashInput =
			"$UserName\$ApplicationName\" +
			"$ENV:COMPUTERNAME\$ENV:USERNAME"
		$KeyPath = (
			"$NasuniPoshApiDataPath\" +
			"$($KeyHashInput.ToLower().GetHashCode()).key"
		)
		$KeyExists = Test-Path $KeyPath

		if ($KeyExists) {
			if (-not $PSCmdlet.ShouldProcess(
				"cached password for user $UserName, app $ApplicationName",
				"Remove")) {
				return
			}

			Write-Verbose (
				"Removing cached password: " +
				"user='$UserName', app='$ApplicationName'."
			)
			Remove-Item $KeyPath -Force
		} else {
			Write-Verbose (
				"No cached password found: " +
				"user='$UserName', app='$ApplicationName'."
			)
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Remove password" `
			-Context @{
				user = $UserName
				app  = $ApplicationName
			} `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
