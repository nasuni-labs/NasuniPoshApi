function Test-Hostname {
	<#
	.SYNOPSIS
		Returns true when text is only a host name or IPv4 address.

	.DESCRIPTION
		Accepts DNS names (including single-label short names and
		names containing underscores) and IPv4 addresses. Rejects
		empty values, whitespace, schemes, userinfo, paths, query
		strings, fragments, host:port forms, and IPv6 literals.
		NMC and NEA host parameters are host identity only. Ports
		are separate parameters.

	.PARAMETER Hostname
		Candidate host string from -NmcHostname or -Hostname.

	.OUTPUTS
		System.Boolean
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[AllowNull()]
		[AllowEmptyString()]
		[string]$Hostname
	)

	if ([string]::IsNullOrWhiteSpace($Hostname)) {
		return $false
	}

	$Candidate = $Hostname.Trim()

	# Host identity only. Reject URL syntax (scheme, path, userinfo,
	# query, fragment), embedded whitespace, and any colon. A colon
	# means either a port or an IPv6 literal. Nasuni appliances
	# answer on fixed standard ports, and callers build URLs by
	# string concatenation, which an IPv6 literal would break.
	if ($Candidate -match '[\s/@?#\\:\[\]]') {
		return $false
	}

	$IsIpv4 = {
		param([string]$Text)
		$Address = $null
		if (-not [System.Net.IPAddress]::TryParse(
			$Text, [ref]$Address)) {
			return $false
		}
		return (
			$Address.AddressFamily -eq
			[System.Net.Sockets.AddressFamily]::InterNetwork
		)
	}

	$IsDnsName = {
		param([string]$Text)
		if ([string]::IsNullOrWhiteSpace($Text)) {
			return $false
		}
		if ($Text.Length -gt 253) {
			return $false
		}
		# RFC 1123 hostname labels with an optional trailing dot.
		# Underscore is also allowed. RFC 1123 forbids it, but
		# Windows DNS and internal zones resolve such names.
		return (
			$Text -match (
				'^(?i)[a-z0-9_]([a-z0-9_\-]{0,61}[a-z0-9_])?' +
				'(\.[a-z0-9_]([a-z0-9_\-]{0,61}[a-z0-9_])?)*\.?$'
			)
		)
	}

	if (& $IsIpv4 $Candidate) { return $true }
	if (& $IsDnsName $Candidate) { return $true }
	return $false
}
