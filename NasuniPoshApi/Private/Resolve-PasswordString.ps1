function Resolve-PasswordString {
	<#
	.SYNOPSIS
		Resolves a password string from the DPAPI credential cache.
	#>

	[CmdletBinding()]
	param (
		[string]$UserName,
		[string]$ApplicationName = "NasuniPoshApi"
	)

	$Result = Get-Password -UserName $UserName `
		-SavePassword -ApplicationName $ApplicationName
	if ($Result -and $Result.Password) {
		Convert-SecureStringToString $Result.Password
	}
}
