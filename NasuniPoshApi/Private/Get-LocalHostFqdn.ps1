function Get-LocalHostFqdn {
	<#
	.SYNOPSIS
		Returns the fully qualified domain name of the local computer.

	.DESCRIPTION
		Reads the hostname and DNS domain suffix from the local TCP/IP
		configuration via .NET. No DNS query is performed. Falls back
		to $env:COMPUTERNAME if the lookup fails or returns an empty
		result.

	.OUTPUTS
		System.String. The FQDN or NetBIOS computer name.
	#>

	[CmdletBinding()]
	param()

	try {
		$NetInfo = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties()
		if ($NetInfo.DomainName) {
			return "$($NetInfo.HostName).$($NetInfo.DomainName)"
		}
		if ($NetInfo.HostName) {
			return $NetInfo.HostName
		}
	} catch { }
	return $env:COMPUTERNAME
}
