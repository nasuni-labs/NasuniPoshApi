function Get-NasuniApiToken {
	<#
	.SYNOPSIS
		Retrieves or creates an authentication token for the Nasuni API.

	.DESCRIPTION
		Manages API authentication tokens for both the NMC API and Data API.
		Tokens are cached in a module-scoped list and reused until they expire.

		NMC API tokens default to 8 hours (configurable on the NMC via
		NMC_API_TOKEN_EXPIRATION in config.ini). Data API tokens do not expire.

		The function handles credential prompting, token request, expiration
		tracking, and caching. Expiration times are stored in UTC to avoid
		sensitivity to system timezone changes (including DST transitions).
		Tokens nearing expiration (within 5 minutes) are discarded to
		account for clock sync differences between hosts.

	.PARAMETER UserName
		Username for API authentication. Domain accounts should use UPN format
		(user@domain.com) for best compatibility with PowerShell and JSON
		escaping. If omitted, you will be prompted via Get-Password.

	.PARAMETER Password
		Password as a plain-text string. Recommended to omit and let the
		caching system handle credentials securely.

	.PARAMETER Hostname
		The hostname or IP address of the NMC (for NMC type) or Edge Appliance
		(for DataAPI type). Mandatory.

	.PARAMETER Type
		Which API to authenticate against: 'NMC' (default) or 'DataAPI'.
		NMC uses token auth via /api/v1.2/auth/login/. DataAPI uses the
		mobile API endpoint.

	.PARAMETER DeviceType
		Device type reported to the Data API. Not used for NMC.
		Default: 'Windows'.

	.EXAMPLE
		Get-NasuniApiToken -Hostname "nmc.example.com" -UserName "admin"

	.EXAMPLE
		Get-NasuniApiToken -Hostname "nea01.example.com" -UserName "admin" -Type "DataAPI"

	.OUTPUTS
		System.String - The authentication token string.

	.NOTES
		NMC API tokens default to 8 hours lifetime (configurable via
		NMC_API_TOKEN_EXPIRATION in config.ini). Tokens are cached in module
		scope and reused across calls. Expiration times are stored in UTC
		and compared against the current UTC time, so timezone changes and
		DST transitions do not affect expiration accuracy. The 5-minute
		expiration buffer accounts for clock sync differences between the
		client and NMC. Data API tokens are reported as non-expiring.

	.LINK
		Get-NasuniApiHeader

	.LINK
		Invoke-NasuniRestMethod
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$Hostname,

		[ValidateSet("NMC", "DataAPI")]
		[string]$Type = "NMC",

		$DeviceType = "Windows"
	)
	
	try {
		if ($Hostname) { $Hostname = $Hostname.Trim() }

		if (-not (Test-Hostname $Hostname)) {
			$ErrorMessage = Format-ErrorMessage `
				-Action "Get token" `
				-Context @{
					host   = $Hostname
					type   = $Type
					reason = $script:ModuleConstants.InvalidHostnameReason
				}
			Write-Error $ErrorMessage
			return
		}

		if (-not (Test-Path variable:script:ApiTokenList) -or
			$null -eq $script:ApiTokenList) {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"Initializing ApiTokenList..."
			)
			$script:ApiTokenList = New-Object `
				System.Collections.Generic.List[PSCustomObject]
		}

		$TokenSelect = $script:ApiTokenList |
			Where-Object { $_.Hostname -eq $Hostname -and $_.Type -eq $Type }

		$Token = $null

		$TokenSelect | ForEach-Object {
			$NowUtc = (Get-Date).ToUniversalTime()
			$Threshold = $NowUtc.AddMinutes(5)
			# Discard tokens within 5 minutes of expiry to account for clock sync differences.
			if (($_.ExpireDateTime -ne "Never") -and ($_.ExpireDateTime -le $Threshold)) {
				$TimeLeft = ($_.ExpireDateTime - $NowUtc)
				Write-Debug (
					"Removing expired token " +
					"(Type: $($_.Type), " +
					"Hostname: $($_.Hostname), " +
					"Expired: $($_.ExpireDateTime) UTC, " +
					"TimeLeft: $([math]::Round($TimeLeft.TotalMinutes, 1))m, " +
					"NowUTC: $NowUtc, " +
					"Threshold: $Threshold)"
				)
				$null = $script:ApiTokenList.Remove($_)
			} else {
				Write-Debug (
					"Found existing token " +
					"(Type: $($_.Type), " +
					"Hostname: $($_.Hostname), " +
					"Expires: $($_.ExpireDateTime) UTC)"
				)
				$Token = $_.Token
			}
		}

		if ($Token) {
			return $Token
		}

		if (-not $UserName) {
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
			
		if (-not $Password) {
			$Password = Resolve-PasswordString -UserName $UserName
		}

		$Token = $null
		$ExpireDateTime = $null

		switch ($Type) {
			"NMC" {
				$Header = New-Object "System.Collections.Generic.Dictionary[[String],[String]]"
				$Header.Add("Accept", 'application/json')
				$Header.Add("Content-Type", 'application/json')

				# If username contains already-escaped backslashes (e.g., DOMAIN\\user),
				# un-escape them so that ConvertTo-Json produces the correct JSON escaping
				if ($UserName -match '\\\\') {
					$UserName = $UserName -replace '\\\\', '\'
				}

				$Credentials = @{ username = $UserName; password = $Password } | ConvertTo-Json

				$TokenUri = "https://$Hostname/api/$($script:ModuleConstants.NmcApiVersion)/auth/login/"

				Write-Debug "Getting NMC token (UserName: $UserName, Uri: $TokenUri)"

				$RestParams = @{
					Hostname = $Hostname
					UserName = $UserName
					Password = $Password
					Uri = $TokenUri
					Method = 'Post'
					Headers = $Header
					Body = $Credentials
					ErrorAction = 'Stop'
				}

				# Suppress verbose output only if debug is not enabled
				if (-not $script:ModuleDebugMode) {
					$RestParams['Verbose'] = $false
				}

				$Result = Invoke-NasuniRestMethod @RestParams

				if (-not $Result.token) {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Get token" `
						-Context @{ host = $Hostname; reason = "API response did not contain a token" }
					Write-Error $ErrorMsg
					return
				}
			
				$Token = $Result.token

				if ($Result.expires) {
					Write-Debug (
						"API expires field: " +
						"'$($Result.expires)' " +
						"(type: $($Result.expires.GetType().Name))"
					)
					try {
						if ($Result.expires -is [DateTime]) {
							$ExpireDateTime = $Result.expires.ToUniversalTime()
							Write-Debug (
								"Expires was DateTime " +
								"(Kind: $($Result.expires.Kind)). " +
								"Converted to UTC: $ExpireDateTime"
							)
						} else {
							$ExpireDateTime = [DateTime]::ParseExact(
								$Result.expires,
								"yyyy-MM-dd'T'HH:mm:ss'UTC'",
								$null
							)
							Write-Debug (
								"ParseExact result: " +
								"$ExpireDateTime " +
								"(Kind: $($ExpireDateTime.Kind))"
							)
						}
					} catch {
						Write-Debug (
							"$($MyInvocation.MyCommand.Name): " +
							"Expiration parse failed: " +
							"$($_.Exception.Message)"
						)
						$ExpireDateTime = $null
					}
				}
			}
			
			"DataAPI" {
				# Build request body (Dictionary is form-encoded by Invoke-WebRequest)
				$Body = New-Object "System.Collections.Generic.Dictionary[[String],[String]]"
				$Body.Add("username", $UserName)
				$Body.Add("password", $Password)
				$Body.Add("device_id", $env:COMPUTERNAME)
				$Body.Add("device_type", $DeviceType)

				$TokenUri = "https://$Hostname/mobileapi/1/auth/login"

				Write-Debug "Getting Data API token (UserName: $UserName, Hostname: $Hostname)"

				$WebRequestParams = @{
					Uri = $TokenUri
					Method = 'Post'
					Body = $Body
					UseBasicParsing = $true
					ErrorAction = 'Stop'
				}
				
				# PS 6+ (Core): Skip certificate check for self-signed certs
				if ($PSVersionTable.PSVersion.Major -ge 6) {
					$WebRequestParams['SkipCertificateCheck'] = $true
				}
				
				# Suppress verbose output only if debug is not enabled
				if (-not $script:ModuleDebugMode) {
					$WebRequestParams['Verbose'] = $false
				}

				Write-ApiTrace -Body $Body

				$Result = Invoke-WebRequest @WebRequestParams

				if (-not $Result) {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Get token" `
						-Context @{ host = $Hostname; reason = "API invocation returned no result" }
					Write-Error $ErrorMsg
					return
				}

				# PS 7 returns header values as string[]; PS 5.1 returns string
				$SecretKey = $Result.Headers.'X-Secret-Key'
				if ($SecretKey -is [array]) { $SecretKey = $SecretKey[0] }

				if (-not $SecretKey) {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Get token" `
						-Context @{ host = $Hostname; reason = "API response did not contain an X-Secret-Key header" }
					Write-Error $ErrorMsg
					return
				}

				$Token = $env:COMPUTERNAME + ":" + $SecretKey
				$ExpireDateTime = "Never"
			}

			default {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Get token" `
					-Context @{ host = $Hostname; reason = "Unknown header type '$Type'" }
				Write-Error $ErrorMsg
				return
			}
		}

		# Clear sensitive credential variables now that the token has been obtained
		if ($Password) { Clear-Variable -Name Password }
		if ($UserName) { Clear-Variable -Name UserName }

		if ($Token) {
			$CachedAtUtc = (Get-Date).ToUniversalTime()
			if (-not $ExpireDateTime) {
				Write-Warning "Failed to capture expiration time for new token. Setting token lifetime to 10 minutes."
				$ExpireDateTime = $CachedAtUtc.AddMinutes(10)
			}

			if ($ExpireDateTime -is [DateTime]) {
				$Lifetime = ($ExpireDateTime - $CachedAtUtc)
				$LifetimeDisplay = "$([math]::Round($Lifetime.TotalMinutes, 1))m"
			} else {
				$LifetimeDisplay = $ExpireDateTime
			}
			Write-Debug (
				"New token cached " +
				"(Type: $Type, Hostname: $Hostname, " +
				"Expires: $ExpireDateTime UTC, " +
				"Lifetime: $LifetimeDisplay, " +
				"CachedAtUTC: $CachedAtUtc)"
			)

			$null = $script:ApiTokenList.Add([PSCustomObject]@{
				Hostname       = $Hostname
				Type           = $Type
				Token          = $Token
				ExpireDateTime = $ExpireDateTime
			})
			
			return $Token
		} else {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Get token" `
				-Context @{ host = $Hostname; reason = "Token is null after acquisition" }
			Write-Error $ErrorMsg
			return
		}
	} catch {
		Write-Debug "$($MyInvocation.MyCommand.Name): An error has occurred: $($_.Exception.Message)"
		$StatusCode = Get-ErrorHttpStatusCode $_
		$ErrorMessage = Format-ErrorMessage `
			-Action "Get token" `
			-Context @{ user = $UserName; host = $Hostname; type = $Type } `
			-Exception $_
		# Write-Error with a string drops the web exception. Keep
		# the HTTP status on the new exception so token retry can
		# require status 429.
		if ($null -ne $StatusCode) {
			$Wrapped = New-Object System.Exception($ErrorMessage)
			$Wrapped |
				Add-Member -NotePropertyName HttpStatusCode `
				-NotePropertyValue $StatusCode -Force
			Write-Error -Exception $Wrapped -Message $ErrorMessage `
				-ErrorId NasuniApiTokenError `
				-Category ConnectionError
		} else {
			Write-Error $ErrorMessage
		}
		return
	}
}
