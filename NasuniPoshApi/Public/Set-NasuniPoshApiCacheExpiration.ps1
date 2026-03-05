function Set-NasuniPoshApiCacheExpiration {
	<#
	.SYNOPSIS
		Sets the default cache TTL for the NasuniPoshApi
		lookup caches.

	.DESCRIPTION
		Adjusts the time-to-live (TTL) shared by the module's
		internal lookup caches:

		- FilerLookup: NEA serial-number-to-object mapping used
		  by most Get-Nasuni* functions for filer_description
		  enrichment.
		- NetworkInfo: NMC web-scraped network details used by
		  Get-NasuniFiler for network_info enrichment.

		Both caches share the same TTL because network info is a
		property of the filer. The default is 300 seconds
		(5 minutes). Use this function to increase or decrease
		the TTL to match your environment's change frequency.

		To bypass the cache entirely for a single call, use the
		-NoCache switch on the individual Get-Nasuni* function
		instead.

	.PARAMETER Seconds
		TTL in seconds for all lookup caches. Must be a
		non-negative integer. Set to 0 to effectively disable
		caching (every enrichment call will re-fetch).

	.EXAMPLE
		Set-NasuniPoshApiCacheExpiration -Seconds 600

		Sets the lookup cache to expire after 10 minutes.

	.EXAMPLE
		Set-NasuniPoshApiCacheExpiration -Seconds 0

		Effectively disables caching. Every enrichment call
		will re-fetch data from the API.

	.OUTPUTS
		None

	.LINK
		Get-NasuniPoshApiCacheExpiration

	.LINK
		Clear-NasuniPoshApiTokenCache
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true, Position = 0)]
		[ValidateRange(0, [int]::MaxValue)]
		[int]$Seconds
	)

	$script:LookupCacheTtlSeconds = $Seconds

	Write-Verbose (
		"$($MyInvocation.MyCommand.Name): " +
		"Lookup cache TTL set to ${Seconds}s."
	)
}
