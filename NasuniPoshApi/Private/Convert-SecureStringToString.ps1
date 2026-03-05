function Convert-SecureStringToString {
	<#
	.SYNOPSIS
		Converts a SecureString to a plaintext string.
	#>

	[CmdletBinding()]
	param(
		[Parameter(Mandatory = $true)]
		[System.Security.SecureString]$SecureString
	)

	$BSTR = [Runtime.InteropServices.Marshal]::SecureStringToBSTR(
		$SecureString
	)
	$String = [Runtime.InteropServices.Marshal]::PtrToStringAuto($BSTR)
	[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($BSTR)

	Write-Output $String
}
