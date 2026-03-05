function Get-NasuniPoshApiCacheExpiration {
	<#
	.SYNOPSIS
		Returns the current cache TTL for the NasuniPoshApi
		lookup caches.

	.DESCRIPTION
		Displays the configured time-to-live (TTL) in seconds
		shared by the module's internal lookup caches. If the
		TTL has not been explicitly set via
		Set-NasuniPoshApiCacheExpiration, returns the module
		default of 300 seconds (5 minutes).

	.EXAMPLE
		Get-NasuniPoshApiCacheExpiration

		Returns an object showing the current Seconds value.

	.OUTPUTS
		PSCustomObject with a Seconds property.

	.LINK
		Set-NasuniPoshApiCacheExpiration
	#>
	[CmdletBinding()]
	param ()

	if ($null -eq $script:LookupCacheTtlSeconds) {
		$script:LookupCacheTtlSeconds = 300
	}

	[PSCustomObject]@{
		Seconds = $script:LookupCacheTtlSeconds
	}
}
