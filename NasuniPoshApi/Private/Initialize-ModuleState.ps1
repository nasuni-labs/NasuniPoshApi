function Initialize-ModuleState {
	<#
	.SYNOPSIS
		Initializes all script-scoped state variables.

	.DESCRIPTION
		Centralizes the setup of every script-scoped variable used
		by the module: constants, throttle stopwatches, caches,
		defaults, and compiled objects. Called once from the module
		loader (.psm1) at import time so that all state is ready
		before any public function runs.

		No script-scoped variable is assigned at file scope
		anywhere in the module. This function is the single
		entry point for all state initialization.

		Safe to call more than once: each guard only sets a
		variable if it has not already been set, so a prior import
		or an individual function's own safety check is never
		overwritten. Individual functions retain their own guards
		as a belt-and-suspenders safety net.
	#>
	[CmdletBinding()]
	param ()

	# --- Module constants (ReadOnly after first init) ---
	# Throttle values match NMC API rate limits:
	#   NMC_API_USER_THROTTLE = 5/sec (200ms) for GET requests
	#   NMC_API_QMAN_THROTTLE = 1/sec (1000ms) for POST/PUT/PATCH/DELETE

	if ($null -eq $script:ModuleConstants) {
		$script:ModuleConstants = @{
			NmcApiVersion          = "v1.2"
			NmcGetThrottleMsec     = 200
			NmcQmanThrottleMsec    = 1000
			ThrottleRetryMax       = 5
			ThrottleRetryMarginSec = 2
			GflRetryTimeoutSec     = 300
			GflRetryDelaySec       = 10
			GflRetryWarnSec        = 30
			DateUFormat            = "%Y-%m-%d %H.%M'%S(%Z)"
			SyncTimingSampleCap    = 5000
			HtmlResponseMarker     = 'The response was HTML, not JSON.'
			InvalidHostnameReason  = (
				'Value is not a valid host name or IP address'
			)
		}
		Set-Variable -Name ModuleConstants -Scope Script -Option ReadOnly
	}

	if ($null -eq $script:ProgressIds) {
		$script:ProgressIds = @{
			Pagination           = 8100
			VolumeReport         = 8200
			SubfolderReport      = 8201
			ImportShare          = 8300
			ImportVolume         = 8400
			ImportNfsExport      = 8500
			ImportAutoCache      = 8600
			ImportGlobalFileLock = 8700
			ImportBlockedClient  = 8800
			ImportFolderQuota    = 8900
			ImportPin            = 9000
		}
		Set-Variable -Name ProgressIds -Scope Script -Option ReadOnly
	}

	# --- Throttle stopwatches ---

	if ($null -eq $script:NmcGetStopwatch) {
		$script:NmcGetStopwatch = $null
	}

	if ($null -eq $script:NmcQmanStopwatch) {
		$script:NmcQmanStopwatch = $null
	}

	# --- Module data path ---
	# Priority: $env:NASUNI_POSH_API_DATA_PATH > $env:LOCALAPPDATA\NasuniPoshApi
	# Directory creation is deferred to first use (via Assert-PoshApiDataPath)

	if ($null -eq $script:NasuniPoshApiDataPath) {
		$script:NasuniPoshApiDataPath = if ($env:NASUNI_POSH_API_DATA_PATH) {
			$env:NASUNI_POSH_API_DATA_PATH
		} else {
			Join-Path $env:LOCALAPPDATA 'NasuniPoshApi'
		}
		Write-Debug "Module Data Path: $script:NasuniPoshApiDataPath"
	}

	# --- Module debug mode (controls the Write-Debug proxy) ---

	if ($null -eq $script:ModuleDebugMode) {
		$script:ModuleDebugMode = $false
	}

	# --- API trace state (PS 4.0 lacks Write-Information) ---

	if ($null -eq $script:NasuniPoshApiTraceEnabled) {
		$script:NasuniPoshApiTraceEnabled = $false
	}

	# --- Lookup caches (keyed by NMC hostname) ---

	if ($null -eq $script:FilerLookupCache) {
		$script:FilerLookupCache = @{}
	}

	if ($null -eq $script:NmcNetworkInfoCache) {
		$script:NmcNetworkInfoCache = @{}
	}

	if ($null -eq $script:VolumeAccessMethodCache) {
		$script:VolumeAccessMethodCache = @{}
	}

	# --- Shared cache TTL default ---

	if ($null -eq $script:LookupCacheTtlSeconds) {
		$script:LookupCacheTtlSeconds = 300
	}

	# --- Subfolder report regex and pattern caches ---

	if ($null -eq $script:ExclusionRegexCache) {
		$script:ExclusionRegexCache = @{}
	}

	if ($null -eq $script:InclusionRegexCache) {
		$script:InclusionRegexCache = @{}
	}

	if ($null -eq $script:RegexBackslash) {
		$RegexOpts = [System.Text.RegularExpressions.RegexOptions]'IgnoreCase, Compiled'
		$script:RegexBackslash = New-Object System.Text.RegularExpressions.Regex `
			-ArgumentList '\\', $RegexOpts
		$script:RegexConsecutiveSlashes = New-Object System.Text.RegularExpressions.Regex `
			-ArgumentList '/{2,}', $RegexOpts
		$script:RegexTrailingSlashes = New-Object System.Text.RegularExpressions.Regex `
			-ArgumentList '/+$', $RegexOpts
	}

	# --- API token cache ---

	if (-not (Test-Path variable:script:ApiTokenList) -or
		$null -eq $script:ApiTokenList) {
		$script:ApiTokenList = New-Object `
			System.Collections.Generic.List[PSCustomObject]
	}

	# --- Sync timing accumulator ---

	if ($null -eq $script:SyncTimingSamples) {
		$script:SyncTimingSamples = New-Object `
			System.Collections.Generic.List[PSCustomObject]
	}

	# --- Last write response (for async sync measurement) ---

	if ($null -eq $script:LastWriteResponse) {
		$script:LastWriteResponse = $null
	}

	# --- PathInfo refresh timing ---

	if ($null -eq $script:NasuniPathInfoRefreshWaitMsec) {
		$script:NasuniPathInfoRefreshWaitMsec = $script:ModuleConstants.NmcGetThrottleMsec
	}
}
