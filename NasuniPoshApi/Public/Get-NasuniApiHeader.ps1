function Get-NasuniApiHeader {
	<#
	.SYNOPSIS
		Builds the HTTP authorization headers needed for Nasuni API calls.

	.DESCRIPTION
		Retrieves (or reuses a cached) authentication token and constructs
		the appropriate HTTP headers for either the NMC API or the Data API.

		For the NMC API, the header uses token-based authentication:
		    Authorization: Token <token>
		For the Data API, the header uses Basic authentication with a
		Base64-encoded token.

		You typically do not need to call this function directly.
		Invoke-NasuniRestMethod calls it automatically when headers are not
		provided.

	.PARAMETER UserName
		Username for NMC or Data API authentication. Domain accounts should
		use UPN format (user@domain.com) for best compatibility.
		If omitted, you will be prompted via Get-Password.

	.PARAMETER Password
		Password as a plain-text string. It is recommended to omit this
		and let the password caching system handle credentials securely.

	.PARAMETER Hostname
		The hostname or IP address of the Nasuni Management Console or
		Edge Appliance. Mandatory.

	.PARAMETER Type
		Which API to authenticate against: "NMC" (default) or "DataAPI".

	.PARAMETER DeviceType
		Device type reported for Data API calls. Not used for NMC API.
		Default: "windows".

	.EXAMPLE
		$Headers = Get-NasuniApiHeader -Hostname "nmc.example.com" -UserName "admin"

		Retrieves NMC API headers for the specified host and user.

	.EXAMPLE
		$Headers = Get-NasuniApiHeader -Hostname "nea01.example.com" -UserName "admin" -Type "DataAPI"

		Retrieves Data API headers for an Edge Appliance.

	.OUTPUTS
		System.Collections.Generic.Dictionary[String,String]
		A dictionary of HTTP headers including the Authorization header.

	.LINK
		Get-NasuniApiToken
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

		$DeviceType = "windows"
	)

	try {
		Write-Debug "Building $Type headers for $Hostname..."

		if (-not $UserName) {
			$UserName = (
				Get-Password -SavePassword -ApplicationName "NasuniPoshApi"
			).UserName
		}

		if (-not $Password) {
			$Password = Resolve-PasswordString -UserName $UserName
		}

		$MaxTokenRetries = 3
		$TokenRetry = 0

		while ($true) {
			try {
				$Token = Get-NasuniApiToken `
					-UserName $UserName `
					-Password $Password `
					-Hostname $Hostname `
					-Type $Type `
					-ErrorAction Stop
				break
			} catch {
				$TokenRetry++
				$TokenErrMsg = $_.Exception.Message
				$StatusCode = Get-ErrorHttpStatusCode $_
				$WaitSeconds = Get-ThrottleWaitSeconds `
					-Message $TokenErrMsg

				if ($TokenRetry -le $MaxTokenRetries -and
					$StatusCode -eq 429 -and
					$null -ne $WaitSeconds) {
					$Margin =
						$script:ModuleConstants.ThrottleRetryMarginSec
					$TotalWait = $WaitSeconds + $Margin

					Write-Warning (
						"Token acquisition throttled (429). " +
						"Waiting $TotalWait seconds before " +
						"retry $TokenRetry of " +
						"$MaxTokenRetries..."
					)

					Start-Sleep -Seconds $TotalWait
					continue
				}

				throw
			}
		}

		if ($Password) { Clear-Variable -Name Password }

		switch ($Type) {
			"NMC" {
				$Header = New-Object `
					"System.Collections.Generic.Dictionary[[String],[String]]"
				$Header.Add("Accept", 'application/json')
				$Header.Add("Content-Type", 'application/json')
				$Header.Add("Authorization", "Token $Token")
				return $Header
			}

			"DataAPI" {
				$Header = New-Object `
					"System.Collections.Generic.Dictionary[[String],[String]]"
				$EncodedToken = [System.Convert]::ToBase64String(
					[System.Text.Encoding]::ASCII.GetBytes($Token)
				)
				$Header.Add("Authorization", "Basic $EncodedToken")
				return $Header
			}

			default {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Get API header" `
					-Context @{ reason = "Unknown header type '$Type'" }
				Write-Error $ErrorMsg
				return
			}
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMsg = Format-ErrorMessage `
			-Action "Get header" `
			-Context @{ user = $UserName; host = $Hostname; type = $Type } `
			-Exception $_
		Write-Error $ErrorMsg
		return
	}
}
