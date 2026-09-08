function Test-NasuniEdgeAppliance {
	<#
	.SYNOPSIS
		Tests connectivity and validates a Nasuni Edge Appliance host.

	.DESCRIPTION
		Performs up to three independent tests on a target NEA:

		1. CIFS: TCP connect to port 445, falls back to 139.
		2. NEA validation: HTTPS download on NeaPort (default 8443),
		   checks response for "Nasuni" string.
		3. DataAPI: Attempts token authentication via Get-NasuniApiToken.

		Each test can be individually skipped. Tests run independently;
		failure of one does not prevent others.

	.PARAMETER Hostname
		DNS name or IP address of the target Nasuni Edge Appliance.

	.PARAMETER NoCifsTest
		Skip the CIFS (SMB) connectivity test.

	.PARAMETER NoDataApiTest
		Skip the DataAPI connectivity test.

	.PARAMETER NoNeaTest
		Skip the NEA validation test.

	.PARAMETER UserName
		Username for DataAPI authentication. If omitted the DataAPI test
		is skipped.

	.PARAMETER Password
		Password for DataAPI authentication.

	.PARAMETER CifsTimeoutMs
		Per-port CIFS timeout in milliseconds. Default: 5000.

	.PARAMETER NeaTimeoutSec
		NEA HTTPS validation timeout in seconds. Default: 30.

	.PARAMETER NeaPort
		NEA HTTPS port. Default: 8443.

	.EXAMPLE
		Test-NasuniEdgeAppliance -Hostname nasuni.example.com `
			-UserName admin -Password pass

		Runs all three tests on the specified host.

	.EXAMPLE
		Test-NasuniEdgeAppliance -Hostname nasuni.example.com `
			-NoDataApiTest -NoNeaTest

		Tests only CIFS connectivity.

	.OUTPUTS
		PSCustomObject (PSTypeName: NasuniEdgeApplianceTestResult)
		with Hostname, CifsTest, NeaTest, DataApiTest, and
		AllTestsPassed properties.

	.LINK
		Test-TcpPort

	.LINK
		Get-NasuniApiToken
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory = $true, Position = 1)]
		[string]$Hostname,

		[switch]$NoCifsTest,

		[switch]$NoDataApiTest,

		[switch]$NoNeaTest,

		[Parameter(Position = 2)]
		[string]$UserName,

		[Parameter(Position = 3)]
		[string]$Password = $(
			if ($UserName) { Resolve-PasswordString -UserName $UserName }
		),

		[int]$CifsTimeoutMs = 5000,

		[int]$NeaTimeoutSec = 30,

		[int]$NeaPort = 8443
	)
	
	try {
		if ($Hostname) { $Hostname = $Hostname.Trim() }

		if (-not (Test-Hostname $Hostname)) {
			$ErrorMessage = Format-ErrorMessage `
				-Action "Test Edge Appliance" `
				-Context @{
					host   = $Hostname
					reason = $script:ModuleConstants.InvalidHostnameReason
				}
			Write-Error $ErrorMessage
			return
		}

		$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
		Write-Verbose "Testing Nasuni Edge Appliance connectivity for host: $Hostname"
		
		$CifsTestResult = $null
		$NeaTestResult = $null
		$DataApiTestResult = $null
		$TestsPerformed = New-Object System.Collections.Generic.List[string]
		
		#region CIFS Test
		if (-not $NoCifsTest) {
			$null = $TestsPerformed.Add("CIFS")
			Write-Verbose "Testing CIFS connectivity (SMB3 port 445, SMB1 port 139)..."

			try {
				$Port = 445
				$SmbTest = Test-TcpPort -ComputerName $Hostname `
					-Port $Port -Timeout $CifsTimeoutMs -Verbose:$false

				if (-not $SmbTest.Connected) {
					$Port = 139
					$SmbOneTest = Test-TcpPort -ComputerName $Hostname `
						-Port $Port -Timeout $CifsTimeoutMs -Verbose:$false
				} else {
					$SmbOneTest = [PSCustomObject]@{
						ComputerName = $Hostname
						Port         = 139
						Connected    = $false
						MSec         = 0
						Message      = 'Not tested (port 445 succeeded)'
					}
				}

				$CifsSuccess = (
					$SmbTest.Connected -or $SmbOneTest.Connected
				)
				if ($SmbTest.Connected) { $ConnectedPort = 445 } elseif ($SmbOneTest.Connected) { $ConnectedPort = 139 } else { $ConnectedPort = $null }

				if ($CifsSuccess) {
					$CifsMsg = "CIFS connectivity successful on port $ConnectedPort"
				} else {
					$CifsMsg = "Port 445: $($SmbTest.Message); " +
						"Port 139: $($SmbOneTest.Message)"
				}

				$CifsTestResult = [PSCustomObject]@{
					Success          = $CifsSuccess
					Port445Connected = $SmbTest.Connected
					Port139Connected = $SmbOneTest.Connected
					ConnectedPort    = $ConnectedPort
					Message          = $CifsMsg
				}

				if ($CifsSuccess) {
					Write-Verbose "CIFS test passed on port $ConnectedPort"
				} else {
					Write-Verbose "CIFS test failed on ports 445 and 139"
				}
			} catch {
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"CIFS test error: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "CIFS test" `
					-Context @{ host = $Hostname } `
					-Exception $_
				$CifsTestResult = [PSCustomObject]@{
					Success          = $false
					Port445Connected = $false
					Port139Connected = $false
					ConnectedPort    = $null
					Message          = $ErrorMessage
				}
				Write-Verbose "CIFS test failed: $ErrorMessage"
			}
		}
		#endregion CIFS Test
		
		#region NEA Test
		if (-not $NoNeaTest) {
			$null = $TestsPerformed.Add("NEA")
			Write-Verbose "Testing NEA validation (HTTPS port $NeaPort)..."

			try {
				$NeaUri = "https://$Hostname`:$NeaPort"
				Write-Debug "Testing URL: $NeaUri"

				$Response = $null
				$Success = $false

				if ($PSVersionTable.PSVersion.Major -ge 6) {
					# PS 7+: Use Invoke-WebRequest with -SkipCertificateCheck
					Write-Debug "PS Core: using Invoke-WebRequest with -SkipCertificateCheck"
					try {
						$WebResult = Invoke-WebRequest `
							-Uri $NeaUri `
							-TimeoutSec $NeaTimeoutSec `
							-SkipCertificateCheck `
							-UseBasicParsing `
							-ErrorAction Stop
						$Response = @{ Content = $WebResult.Content }
						$Success = $true
						Write-Debug "Successfully connected to target host"
					} catch {
						Write-Debug (
							"Connection attempt failed: " +
							"$($_.Exception.Message)"
						)
					}
				} else {
					# PS 5.1: Use HttpWebRequest with manual TLS/cert config
					$OriginalSecurityProtocol =
						[Net.ServicePointManager]::SecurityProtocol
					$OriginalCertCallback =
						[System.Net.ServicePointManager]::ServerCertificateValidationCallback

					try {
						Write-Debug "Configuring TLS settings"
						[Net.ServicePointManager]::SecurityProtocol =
							[Net.SecurityProtocolType]::Tls -bor
							[Net.SecurityProtocolType]::Tls11 -bor
							[Net.SecurityProtocolType]::Tls12

						try {
							[Net.ServicePointManager]::SecurityProtocol =
								[Net.ServicePointManager]::SecurityProtocol -bor
								[Net.SecurityProtocolType]::Tls13
							Write-Debug "TLS 1.3 support enabled"
						} catch {
							Write-Debug "TLS 1.3 not available"
						}

						[System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
						Write-Debug "Certificate validation disabled"
						Write-Debug "Attempting connection to $Hostname"

						try {
							$Request = [System.Net.HttpWebRequest]::Create(
								$NeaUri
							)
							$Request.Timeout = $NeaTimeoutSec * 1000
							$Request.UserAgent = "Mozilla/5.0 " +
								"(Windows NT 10.0; Win64; x64) " +
								"AppleWebKit/537.36"
							$Request.Proxy =
								[System.Net.WebRequest]::DefaultWebProxy
							$Request.Proxy.Credentials =
								[System.Net.CredentialCache]::DefaultNetworkCredentials

							$WebResponse = $Request.GetResponse()
							try {
								$Reader = New-Object System.IO.StreamReader(
									$WebResponse.GetResponseStream()
								)
								$Content = $Reader.ReadToEnd()
								$Reader.Close()
							} finally {
								$WebResponse.Close()
							}
							$Response = @{ Content = $Content }
							$Success = $true
							Write-Debug "Successfully connected to target host"
						} catch {
							Write-Debug (
								"Connection attempt failed: " +
								"$($_.Exception.Message)"
							)
						}
					} finally {
						Write-Debug "Restoring TLS and cert validation settings"
						[Net.ServicePointManager]::SecurityProtocol =
							$OriginalSecurityProtocol
						[System.Net.ServicePointManager]::ServerCertificateValidationCallback =
							$OriginalCertCallback
					}
				}

				if (-not $Success) {
					$NeaTestResult = [PSCustomObject]@{
						Success = $false
						Message = "Could not connect on port $NeaPort"
					}
					Write-Verbose "NEA test failed: Could not connect"
				} elseif (-not $Response.Content.Contains("Nasuni")) {
					$NeaTestResult = [PSCustomObject]@{
						Success = $false
						Message = "Response does not contain 'Nasuni'"
					}
					Write-Verbose "NEA test failed: Not a Nasuni appliance"
				} else {
					$NeaTestResult = [PSCustomObject]@{
						Success = $true
						Message = "Target host is a Nasuni Edge Appliance"
					}
					Write-Verbose "NEA test passed"
				}
			} catch {
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"NEA test error: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "NEA test" `
					-Context @{ host = $Hostname; port = $NeaPort } `
					-Exception $_
				$NeaTestResult = [PSCustomObject]@{
					Success = $false
					Message = $ErrorMessage
				}
				Write-Verbose "NEA test failed: $ErrorMessage"
			}
		}
		#endregion NEA Test
		
		#region DataAPI Test
		if (-not $NoDataApiTest) {
			if ([string]::IsNullOrWhiteSpace($UserName) -or
				[string]::IsNullOrWhiteSpace($Password)) {
				Write-Verbose "DataAPI test skipped: credentials required"
				$DataApiTestResult = [PSCustomObject]@{
					Success = $null
					Message = "Skipped: UserName and Password required"
				}
			} else {
				$null = $TestsPerformed.Add("DataAPI")
				Write-Verbose "Testing DataAPI connectivity..."

				try {
					$TokenParams = @{
						UserName    = $UserName
						Password    = $Password
						Hostname    = $Hostname
						Type        = "DataAPI"
						ErrorAction = 'Stop'
					}
					$Token = Get-NasuniApiToken @TokenParams

					if ($Token) {
						$DataApiTestResult = [PSCustomObject]@{
							Success = $true
							Message = "DataAPI authentication successful"
						}
						Write-Verbose "DataAPI test passed"
					} else {
						$DataApiTestResult = [PSCustomObject]@{
							Success = $false
							Message = "No token returned"
						}
						Write-Verbose "DataAPI test failed: No token returned"
					}
				} catch {
					Write-Debug (
						"$($MyInvocation.MyCommand.Name): " +
						"DataAPI test error: $($_.Exception.Message)"
					)
					$ErrorMessage = Format-ErrorMessage `
						-Action "DataAPI test" `
						-Context @{
							host = $Hostname
							user = $UserName
						} `
						-Exception $_
					$DataApiTestResult = [PSCustomObject]@{
						Success = $false
						Message = $ErrorMessage
					}
					Write-Verbose "DataAPI test failed: $ErrorMessage"
				}
			}
		}
		#endregion DataAPI Test
		
		#region Aggregate results
		$PerformedTests = New-Object System.Collections.Generic.List[PSCustomObject]
		if ($null -ne $CifsTestResult) {
			$null = $PerformedTests.Add($CifsTestResult)
		}
		if ($null -ne $NeaTestResult) {
			$null = $PerformedTests.Add($NeaTestResult)
		}
		if ($null -ne $DataApiTestResult -and
			$null -ne $DataApiTestResult.Success) {
			$null = $PerformedTests.Add($DataApiTestResult)
		}

		$AllTestsPassed = $true
		foreach ($Test in $PerformedTests) {
			if ($Test.Success -eq $false) {
				$AllTestsPassed = $false
				break
			}
		}

		$Result = [PSCustomObject]@{
			PSTypeName     = 'NasuniEdgeApplianceTestResult'
			Hostname       = $Hostname
			CifsTest       = $CifsTestResult
			NeaTest        = $NeaTestResult
			DataApiTest    = $DataApiTestResult
			AllTestsPassed = $AllTestsPassed
		}

		$Stopwatch.Stop()
		if ($TestsPerformed.Count -gt 0) {
			$TestsPerformedList = $TestsPerformed -join ", "
		} else {
			$TestsPerformedList = "None"
		}
		Write-Debug (
			"NEA test completed in " +
			"$($Stopwatch.ElapsedMilliseconds) ms. " +
			"Tests: $TestsPerformedList"
		)

		return $Result
		#endregion Aggregate results
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Test Nasuni Edge Appliance" `
			-Context @{ host = $Hostname } `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
