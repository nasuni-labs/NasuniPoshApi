function Set-TlsType {
	<#
	.SYNOPSIS
		Configures the .NET security protocol to include TLS 1.2.
	#>

	[CmdletBinding()]
	param()

	# PS 4.0/5.1 (Desktop): Force TLS 1.2 (requires .NET 4.5+)
	# PS 6+ (Core): TLS is managed by the .NET Core runtime and
	# OS settings -- no manual override needed
	if ($PSVersionTable.PSVersion.Major -lt 6) {
		[Net.ServicePointManager]::SecurityProtocol =
			[Net.SecurityProtocolType]::Tls12
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"Security protocol set to TLS 1.2."
		)
	} else {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"PS Core detected -- TLS managed by " +
			".NET Core runtime."
		)
	}
}
