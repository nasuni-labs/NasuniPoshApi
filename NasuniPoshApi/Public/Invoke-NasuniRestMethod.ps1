function Invoke-NasuniRestMethod {
	<#
	.SYNOPSIS
		Invokes a Nasuni API REST method with built-in authentication, throttling, and error handling.

	.DESCRIPTION
		Central function for all Nasuni API communication. Handles:
		- Authentication: automatic token acquisition if not anonymous
		- Token refresh: 401 errors trigger one transparent re-authentication
		  attempt (clears the cached token and retries with a fresh one)
		- Request throttling to respect NMC API rate limits
		  (GET: 5 requests/sec, write operations: 1 request/sec via QMAN)
		- Automatic pagination: GET responses with a next URL
		  are followed until all items are collected
		- PowerShell Core certificate handling
		- Standardized error formatting

		The NMC API throttles GET requests at 5/second (NMC_API_USER_THROTTLE) and
		POST/PUT/PATCH/DELETE at 1/second (NMC_API_QMAN_THROTTLE). This function
		enforces those limits by tracking elapsed time between requests.

		For paginated GET responses the function collects all pages
		transparently. The returned object preserves the standard
		.items structure so callers do not need pagination awareness.

	.PARAMETER Method
		HTTP method. Mandatory. Valid values: Default, Delete, Get, Head, Merge,
		Options, Patch, Post, Put, Trace.

	.PARAMETER Uri
		Full URI for the API endpoint. Mandatory.

	.PARAMETER Anonymous
		Use anonymous (unauthenticated) headers. Mutually exclusive with
		UserName/Password.

	.PARAMETER UserName
		Username for API authentication. If omitted for authenticated requests,
		you will be prompted.

	.PARAMETER Password
		Password. Recommended to omit and let caching handle it.

	.PARAMETER Hostname
		NMC or Edge Appliance hostname. Mandatory.

	.PARAMETER Type
		"NMC" (default) or "DataAPI".

	.PARAMETER Headers
		Pre-built headers dictionary. If not provided, headers are obtained
		automatically.

	.PARAMETER Body
		Request body. JSON text for a normal NMC call, or a
		dictionary for DataAPI. A multipart upload passes the
		form text here and sets ContentType to match.

	.PARAMETER ContentType
		Replaces the JSON content type for this request.
		New-NasuniEncryptionKey uses multipart/form-data.
		Other calls leave this unset.

	.PARAMETER MaxItems
		Maximum number of items to collect during pagination. When
		specified, the pagination loop stops early after collecting
		this many items. Passed by Get-* functions when the caller
		specifies -First. Not intended for direct use.

	.PARAMETER TailItems
		Return only the last N items from a paginated result set.
		After the initial request (which provides total), the
		function calculates the correct offset and re-fetches from
		there. Passed by Get-* functions when the caller specifies
		-Last. Not intended for direct use.

	.EXAMPLE
		Invoke-NasuniRestMethod -Method Get `
			-Uri "https://nmc.example.com/api/v1.2/volumes/?limit=100&offset=0" `
			-Hostname "nmc.example.com"

	.EXAMPLE
		Invoke-NasuniRestMethod -Method Post -Uri $Uri `
			-Hostname "nmc.example.com" -Body $JsonBody

	.OUTPUTS
		PSObject - The deserialized API response.

	.NOTES
		Rate limiting is enforced automatically. GET requests are throttled to
		200ms apart (5/sec) and write operations to 1000ms apart (1/sec). These
		match the NMC API defaults (NMC_API_USER_THROTTLE and
		NMC_API_QMAN_THROTTLE).

		On PowerShell Core, -SkipCertificateCheck is added automatically to
		support self-signed NMC certificates.

	.LINK
		Get-NasuniApiHeader

	.LINK
		Get-NasuniApiToken
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		[ValidateSet('Default','Delete','Get','Head','Merge','Options','Patch','Post','Put','Trace')]
		[string]$Method,

		[Parameter(Position = 2, Mandatory = $true)]
		[string]$Uri,

		[Parameter(ParameterSetName='Anonymous')]
		[switch]$Anonymous,

		[Parameter(ParameterSetName='Authenticated')]
		[string]$UserName,

		[Parameter(ParameterSetName='Authenticated')]
		[string]$Password = $(
			if ($UserName) { Resolve-PasswordString -UserName $UserName }
		),

		[Parameter(Mandatory = $true)]
		[string]$Hostname,

		[ValidateSet("NMC", "DataAPI")]
		[string]$Type = "NMC",

		$Headers,

		$Body,

		[string]$ContentType,

		[int]$MaxItems = 0,

		[int]$TailItems = 0
	)
	
	try {
		$RawHostname = $Hostname
		if ($Hostname) { $Hostname = $Hostname.Trim() }

		if (-not (Test-Hostname $Hostname)) {
			throw (Format-ErrorMessage `
				-Action "Invoke REST method" `
				-Context @{
					host   = $Hostname
					type   = $Type
					reason = $script:ModuleConstants.InvalidHostnameReason
				})
		}

		# Callers often build $Uri from the original host before
		# this function trims. Apply the same trimmed host to the
		# request URL so validation and HTTP use one value.
		if ($Uri -and $RawHostname -and
			$RawHostname -ne $Hostname) {
			$RawPrefix = "https://$RawHostname"
			$TrimPrefix = "https://$Hostname"
			if ($Uri.StartsWith($RawPrefix)) {
				$Uri = $TrimPrefix +
					$Uri.Substring($RawPrefix.Length)
			}
		}

		if (-not $Anonymous) {
			if ($null -eq $UserName) {
				$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
				
				if ($null -eq $UserName) {
					return
				}
			}
			
			if (-not $Password) {
				$Password = Resolve-PasswordString -UserName $UserName
			}
		}
		
		if (-not $script:NmcGetStopwatch) {
			$script:NmcGetStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
		}

		if (-not $script:NmcQmanStopwatch) {
			$script:NmcQmanStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
		}

		if (-not $Anonymous -and -not $Headers) {
			try {
				$HeaderParams = @{
					UserName = $UserName
					Password = $Password
					Type = $Type
					Hostname = $Hostname
					ErrorAction = 'Stop'
				}
			
				$Headers = Get-NasuniApiHeader @HeaderParams
			
				if (-not $Headers) {
					throw "No headers acquired."
				}
			} catch {
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"Header acquisition failed: " +
					"$($_.Exception.Message)"
				)
				throw
			}
		}
		
		if ($Method -ne 'Get' -and
			-not $PSCmdlet.ShouldProcess(
				"$Method $Uri", "Execute API call")) {
			return
		}

		Write-Debug "$Method $Uri"

		# Throttle the API call as needed.
		if ($Type -eq "NMC") {
			switch ($Method) {
				"Get" {
					$SleepMsec = $script:ModuleConstants.NmcGetThrottleMsec `
						- $script:NmcGetStopwatch.Elapsed.TotalMilliseconds
				}
			
				default {
					$SleepMsec = $script:ModuleConstants.NmcQmanThrottleMsec `
						- $script:NmcQmanStopwatch.Elapsed.TotalMilliseconds
				}
			}
		}
		
		if ($SleepMsec -gt 0) {
			Start-Sleep -Milliseconds $SleepMsec
		}
		
		if ($Anonymous -and -not $Headers) {
			$Headers = @{
				"Accept"       = "application/json"
				"Content-Type" = "application/json"
			}
		}

		if ($ContentType -and $Headers) {
			$Headers['Content-Type'] = [string]$ContentType
		}
		
		Write-ApiTrace -Headers $Headers -Body $Body

		# Windows PowerShell appends charset=utf-8 when the
		# body is a string. Send a multipart form as UTF-8
		# bytes so the boundary stays the content type.
		$RequestBody = $Body
		if ($ContentType -like 'multipart/form-data*' -and
			$Body -is [string]) {
			$RequestBody =
				[System.Text.Encoding]::UTF8.GetBytes($Body)
		}
		
		$RestParams = @{
			Uri         = $Uri
			Method      = $Method
			Headers     = $Headers
			Body        = $RequestBody
			Verbose     = $false
			ErrorAction = 'SilentlyContinue'
		}
		
		# PS 6+ (Core): Skip certificate check for self-signed certs
		if ($PSVersionTable.PSVersion.Major -ge 6) {
			$RestParams['SkipCertificateCheck'] = $true
		}
		
		$ThrottleRetries = 0
		$ThrottleRetryMax = $script:ModuleConstants.ThrottleRetryMax
		$TokenRefreshed = $false

		while ($true) {
			$RestCallError = $null
			$Response = Invoke-RestMethod @RestParams `
				-ErrorVariable RestCallError

			if ($RestCallError.Count -gt 0) {
				$ErrRecord = $RestCallError[0]
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"Request error: " +
					"$($ErrRecord.Exception.Message)"
				)
				Write-ApiTrace -ErrorRecord $ErrRecord
				$StatusCode = $null
				try {
					if ($ErrRecord.Exception.Response) {
						$StatusCode =
							[int]$ErrRecord.Exception.Response.StatusCode
					}
				} catch { }

				if ($StatusCode -eq 401 -and
					-not $TokenRefreshed -and
					-not $Anonymous -and
					$HeaderParams) {
					Write-Debug (
						"$($MyInvocation.MyCommand.Name): " +
						"Received 401; refreshing token and " +
						"retrying once."
					)
					Clear-NasuniPoshApiTokenCache `
						-Hostname $Hostname -Type $Type
					$Headers = Get-NasuniApiHeader @HeaderParams
					if ($ContentType) {
						$Headers['Content-Type'] = [string]$ContentType
					}
					$RestParams['Headers'] = $Headers
					$TokenRefreshed = $true
					continue
				}

				$ThrottleRetries++
				$Retrying = $false

				if ($ThrottleRetries -le $ThrottleRetryMax) {
					$RetryParams = @{
						ErrorRecord = $ErrRecord
						RetryNumber = $ThrottleRetries
						MaxRetries  = $ThrottleRetryMax
					}
					$Retrying = Wait-ApiThrottleRetry @RetryParams
				}

				if ($Retrying) { continue }

				$DetailsMessage = Get-ErrorDetailsMessage $ErrRecord
				if ($DetailsMessage) {
					$ErrRecord.Exception |
						Add-Member -NotePropertyName ApiResponseBody `
						-NotePropertyValue $DetailsMessage `
						-Force
				}
				throw $ErrRecord.Exception
			}

			break
		}

		if ($ThrottleRetries -gt 0) {
			Write-Debug "Request succeeded after $ThrottleRetries throttle retry(ies)."
		}
		
		if ($Response) {
			Write-ApiTrace -Response $Response
		}

		if ($Method -eq 'Get' -and $null -ne $Response.total) {
			Write-Debug (
				"Paging: total=$($Response.total), " +
				"offset=$($Response.offset), " +
				"limit=$($Response.limit), " +
				"next=$(if ($Response.next) { 'yes' } else { 'null' })"
			)
		}

		# -- TailItems: recalculate offset to fetch only the tail --
		if ($TailItems -gt 0 -and
			$Method -eq 'Get' -and
			$null -ne $Response.total -and
			$Response.total -gt 0 -and
			$TailItems -lt $Response.total) {

			$TailOffset = $Response.total - $TailItems
			$CleanUri = $Uri `
				-replace '[?&]limit=\d+', '' `
				-replace '[?&]offset=\d+', ''
			$CleanUri = $CleanUri -replace '\?$', ''
			$TailJoiner = if ($CleanUri.Contains('?')) {
				'&'
			} else { '?' }
			$TailUri = "${CleanUri}${TailJoiner}" +
				"limit=${TailItems}&offset=${TailOffset}"

			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"TailItems=$TailItems, total=" +
				"$($Response.total), re-fetching from " +
				"offset=$TailOffset"
			)

			$RestParams['Uri'] = $TailUri

			if ($Type -eq "NMC") {
				$SleepMsec =
					$script:ModuleConstants.NmcGetThrottleMsec `
					- $script:NmcGetStopwatch.Elapsed.TotalMilliseconds
				if ($SleepMsec -gt 0) {
					Start-Sleep -Milliseconds $SleepMsec
				}
			}

			$TailThrottleRetries = 0
			$TailTokenRefreshed = $false

			while ($true) {
				$RestCallError = $null
				$Response = Invoke-RestMethod @RestParams `
					-ErrorVariable RestCallError

				if ($RestCallError.Count -gt 0) {
					$ErrRecord = $RestCallError[0]
					Write-Debug (
						"$($MyInvocation.MyCommand.Name): " +
						"TailItems re-fetch error: " +
						"$($ErrRecord.Exception.Message)"
					)
					Write-ApiTrace -ErrorRecord $ErrRecord
					$TailStatusCode = $null
					try {
						if ($ErrRecord.Exception.Response) {
							$TailStatusCode =
								[int]$ErrRecord.Exception.Response.StatusCode
						}
					} catch { }

					if ($TailStatusCode -eq 401 -and
						-not $TailTokenRefreshed -and
						-not $Anonymous -and
						$HeaderParams) {
						Write-Debug (
							"$($MyInvocation.MyCommand.Name): " +
							"TailItems received 401; " +
							"refreshing token."
						)
						Clear-NasuniPoshApiTokenCache `
							-Hostname $Hostname -Type $Type
						$Headers =
							Get-NasuniApiHeader @HeaderParams
						$RestParams['Headers'] = $Headers
						$TailTokenRefreshed = $true
						continue
					}

					$TailThrottleRetries++
					$Retrying = $false

					if ($TailThrottleRetries -le $ThrottleRetryMax) {
						$RetryParams = @{
							ErrorRecord = $ErrRecord
							RetryNumber = $TailThrottleRetries
							MaxRetries  = $ThrottleRetryMax
						}
						$Retrying =
							Wait-ApiThrottleRetry @RetryParams
					}

					if ($Retrying) { continue }

					$DetailsMessage = Get-ErrorDetailsMessage $ErrRecord
					if ($DetailsMessage) {
						$ErrRecord.Exception |
							Add-Member -NotePropertyName ApiResponseBody `
							-NotePropertyValue $DetailsMessage `
							-Force
					}
					throw $ErrRecord.Exception
				}

				break
			}

			if ($TailThrottleRetries -gt 0) {
				Write-Debug (
					"TailItems re-fetch succeeded after " +
					"$TailThrottleRetries throttle " +
					"retry(ies)."
				)
			}

			$script:NmcGetStopwatch =
				[System.Diagnostics.Stopwatch]::StartNew()

			if ($Response) {
				Write-ApiTrace -Response $Response
			}

			$MaxItems = $TailItems
		}

		# -- MaxItems: check if first page already satisfies ------
		if ($MaxItems -gt 0 -and
			$Response.items -and
			@($Response.items).Count -ge $MaxItems) {

			$Response.items =
				@($Response.items) |
				Select-Object -First $MaxItems
			return $Response
		}

		$HasMoreItems = $false
		if ($Response.items -and
			$null -ne $Response.total -and
			$Response.total) {
			$HasMoreItems =
				@($Response.items).Count -lt $Response.total
		}

		if ($Method -eq 'Get' -and
			($Response.next -or $HasMoreItems)) {
			$DedupMaxRetries = 3
			$DuplicateDetected = $false
			$DuplicateId = $null
			$OriginalUri = $Uri

			:pagination for (
				$DedupAttempt = 1
				$DedupAttempt -le $DedupMaxRetries
				$DedupAttempt++
			) {
				$AllItems =
					New-Object System.Collections.Generic.List[PSObject]
				$SeenIds =
					New-Object 'System.Collections.Generic.HashSet[string]'
				$DuplicateDetected = $false
				$DuplicateId = $null

				if ($Response.items) {
					foreach ($Item in $Response.items) {
						$null = $AllItems.Add($Item)
						if ($null -ne $Item.id) {
							$null = $SeenIds.Add(
								[string]$Item.id
							)
						}
					}
				}

				$Total = $Response.total

				$EffectiveTotal = if ($MaxItems -gt 0) {
					[math]::Min($Total, $MaxItems)
				} else { $Total }

				Write-Debug (
					"$($AllItems.Count) of $EffectiveTotal items " +
					"retrieved. Fetching remaining pages..."
				)

				$PageNumber = 1
				while ($AllItems.Count -lt $EffectiveTotal) {
					$PageNumber++

					Write-Debug (
						"Requesting page $PageNumber " +
						"($($AllItems.Count) of $Total)..."
					)

					if ($Type -eq "NMC") {
						$SleepMsec =
							$script:ModuleConstants.NmcGetThrottleMsec `
							- $script:NmcGetStopwatch.Elapsed.TotalMilliseconds
						if ($SleepMsec -gt 0) {
							Start-Sleep -Milliseconds $SleepMsec
						}
					}

					$ReFetching = $false

					if ($Response.next) {
						$RestParams['Uri'] = $Response.next
					} else {
						$ReFetching = $true

						Write-Warning (
							"API returned null 'next' URL with " +
							"$($AllItems.Count) of $Total items " +
							"collected. Re-fetching all items in " +
							"a single request."
						)

						$CleanUri = $OriginalUri `
							-replace '[?&]limit=\d+', '' `
							-replace '[?&]offset=\d+', ''
						$CleanUri = $CleanUri -replace '\?$', ''
						$Joiner = if ($CleanUri.Contains('?')) `
							{ '&' } else { '?' }
						$RestParams['Uri'] =
							"${CleanUri}${Joiner}limit=${Total}&offset=0"

						Write-Debug (
							"Re-fetch URL: $($RestParams['Uri'])"
						)
					}

					$PageThrottleRetries = 0
					$PageTokenRefreshed = $false

					while ($true) {
						$RestCallError = $null
						$Response = Invoke-RestMethod @RestParams `
							-ErrorVariable RestCallError

						if ($RestCallError.Count -gt 0) {
							$ErrRecord = $RestCallError[0]
							Write-Debug (
								"$($MyInvocation.MyCommand.Name): " +
								"Pagination error: " +
								"$($ErrRecord.Exception.Message)"
							)
							Write-ApiTrace -ErrorRecord $ErrRecord
							$PgStatusCode = $null
							try {
								if ($ErrRecord.Exception.Response) {
									$PgStatusCode =
										[int]$ErrRecord.Exception.Response.StatusCode
								}
							} catch { }

							if ($PgStatusCode -eq 401 -and
								-not $PageTokenRefreshed -and
								-not $Anonymous -and
								$HeaderParams) {
								Write-Debug (
									"$($MyInvocation.MyCommand.Name): " +
									"Pagination received 401; " +
									"refreshing token."
								)
								Clear-NasuniPoshApiTokenCache `
									-Hostname $Hostname -Type $Type
								$Headers =
									Get-NasuniApiHeader @HeaderParams
								$RestParams['Headers'] = $Headers
								$PageTokenRefreshed = $true
								continue
							}

							$PageThrottleRetries++
							$Retrying = $false

							if ($PageThrottleRetries -le $ThrottleRetryMax) {
								$RetryParams = @{
									ErrorRecord = $ErrRecord
									RetryNumber = $PageThrottleRetries
									MaxRetries  = $ThrottleRetryMax
								}
								$Retrying = Wait-ApiThrottleRetry @RetryParams
							}

							if ($Retrying) { continue }

							$DetailsMessage = Get-ErrorDetailsMessage $ErrRecord
							if ($DetailsMessage) {
								$ErrRecord.Exception |
									Add-Member -NotePropertyName ApiResponseBody `
									-NotePropertyValue $DetailsMessage `
									-Force
							}
							throw $ErrRecord.Exception
						}

						break
					}

					if ($PageThrottleRetries -gt 0) {
						Write-Debug "Page request succeeded after $PageThrottleRetries throttle retry(ies)."
					}

					$script:NmcGetStopwatch =
						[System.Diagnostics.Stopwatch]::StartNew()

					if ($Response) {
						Write-ApiTrace -Response $Response
					}

					if ($ReFetching) {
						$AllItems.Clear()
						$SeenIds.Clear()
						if ($Response.items) {
							$AllItems.AddRange(
								[PSObject[]]$Response.items
							)
						}
						break
					}

					if ($Response.items) {
						foreach ($Item in $Response.items) {
							if ($null -ne $Item.id -and
								-not $SeenIds.Add(
									[string]$Item.id
								)) {
								$DuplicateDetected = $true
								$DuplicateId = [string]$Item.id
								break
							}
							$null = $AllItems.Add($Item)
							if ($MaxItems -gt 0 -and
								$AllItems.Count -ge $MaxItems) {
								break
							}
						}
						if ($DuplicateDetected) { break }
						if ($MaxItems -gt 0 -and
							$AllItems.Count -ge $MaxItems) {
							break
						}
					} else {
						Write-Debug (
							"Page $PageNumber returned no items; " +
							"stopping pagination."
						)
						break
					}

					if ($Total -gt 0) {
						$PagingPercent = [math]::Min(
							[math]::Floor(
								($AllItems.Count / $Total) * 100
							), 100
						)
					} else {
						$PagingPercent = 0
					}
					Write-Progress `
						-Id $script:ProgressIds.Pagination `
						-Activity "Retrieving items" `
						-Status (
							"$($AllItems.Count) of " +
							"$Total (page $PageNumber)"
						) `
						-PercentComplete $PagingPercent
				}

				if (-not $DuplicateDetected) {
					break pagination
				}

				if ($DedupAttempt -lt $DedupMaxRetries) {
					Write-Warning (
						"Duplicate item '$DuplicateId' detected " +
						"during pagination (attempt $DedupAttempt " +
						"of $DedupMaxRetries). Restarting. " +
						"URL: $($RestParams['Uri'])"
					)
					$RestParams['Uri'] = $OriginalUri
					$RestCallError = $null
					$Response = Invoke-RestMethod @RestParams `
						-ErrorVariable RestCallError
					if ($RestCallError.Count -gt 0) {
						$ErrRecord = $RestCallError[0]
						$DetailsMessage = Get-ErrorDetailsMessage $ErrRecord
						if ($DetailsMessage) {
							$ErrRecord.Exception |
								Add-Member -NotePropertyName ApiResponseBody `
								-NotePropertyValue $DetailsMessage `
								-Force
						}
						throw $ErrRecord.Exception
					}
					$script:NmcGetStopwatch =
						[System.Diagnostics.Stopwatch]::StartNew()
					if ($Response) {
						Write-ApiTrace -Response $Response
					}
				}
			}

			Write-Progress `
				-Id $script:ProgressIds.Pagination `
				-Activity "Retrieving items" `
				-Completed

			if ($DuplicateDetected) {
				throw (New-Object System.Exception(
					"Duplicate item '$DuplicateId' detected after " +
					"$DedupMaxRetries attempts. " +
					"URL: $($RestParams['Uri'])"))
			}

			if ($MaxItems -gt 0 -and
				$AllItems.Count -gt $MaxItems) {
				$AllItems = New-Object `
					System.Collections.Generic.List[PSObject](
					$AllItems.GetRange(0, $MaxItems)
				)
			}

			Write-Verbose (
				"All $($AllItems.Count) items retrieved."
			)

			$Response = [PSCustomObject]@{
				items    = $AllItems
				total    = $Total
				next     = $null
				offset   = 0
				limit    = $Total
				previous = $null
			}
		}

		if ($Method -ne 'Get') {
			$script:LastWriteResponse = $Response
		}

		return $Response
	} catch {
		# Re-throw so the ErrorRecord (with ErrorDetails and
		# ApiResponseBody NoteProperty) reaches the caller's
		# catch block intact. Formatting and Write-Error happen
		# in the public wrapper functions, not here.
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		throw
	} finally {
		# Record the time of this API call.
		switch ($Method) {
			"Get" {
				Write-Debug "$($MyInvocation.MyCommand.Name): Resetting the last Get time."
				$script:NmcGetStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
			}
			
			default {
				Write-Debug "$($MyInvocation.MyCommand.Name): Resetting the last Qman time."
				$script:NmcQmanStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
			}
		}
	}
}
