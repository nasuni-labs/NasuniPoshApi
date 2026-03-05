function Test-TcpPort {
	<#
	.SYNOPSIS
		Tests TCP connectivity to a specified port on a remote host.

	.DESCRIPTION
		Attempts an asynchronous TCP connection to the specified port(s) on
		the target host with configurable timeout. Each port is tested
		independently and results are returned as objects.

	.PARAMETER ComputerName
		Hostname or IP address of the target computer. Accepts pipeline
		input by value and by property name.

	.PARAMETER Port
		TCP port number(s) to test. Accepts an array. Common ports:
		445 (SMB3), 139 (SMB1), 8443 (NEA HTTPS).

	.PARAMETER Timeout
		Timeout in milliseconds for each connection attempt. Default: 5000.

	.EXAMPLE
		Test-TcpPort -ComputerName nasuni.example.com -Port 445

	.EXAMPLE
		Test-TcpPort -ComputerName 192.168.1.100 -Port @(445, 139) `
			-Timeout 3000

	.OUTPUTS
		PSCustomObject with ComputerName, Port, Connected (bool), MSec,
		and Message properties.

	.LINK
		Test-NasuniEdgeAppliance
	#>
	[CmdletBinding()]
	param (
		[Parameter(
			Position = 0, Mandatory = $true,
			ValueFromPipeline = $true,
			ValueFromPipelineByPropertyName = $true
		)]
		[string]$ComputerName,

		[Parameter(
			Position = 1, Mandatory = $true,
			ValueFromPipeline = $true,
			ValueFromPipelineByPropertyName = $true
		)]
		[Int32[]]$Port,

		[Int32]$Timeout = 5000
	)

	process {
		foreach ($PortNum in $Port) {
			Write-Debug "$ComputerName : Connecting to port $PortNum..."

			$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
			$TcpClient = $null

			try {
				$TcpClient = New-Object System.Net.Sockets.TCPClient
				$Connection = $TcpClient.BeginConnect(
					$ComputerName, $PortNum, $null, $null
				)
				$Wait = $Connection.AsyncWaitHandle.WaitOne(
					$Timeout, $false
				)

				if (-not $Wait) {
					[pscustomobject]@{
						ComputerName = $ComputerName
						Port         = $PortNum
						Connected    = $false
						MSec         = $Timeout
						Message      = 'Connection timed out'
					}
				} else {
					try {
						$null = $TcpClient.EndConnect($Connection)
						[pscustomobject]@{
							ComputerName = $ComputerName
							Port         = $PortNum
							Connected    = $true
							MSec         = $Stopwatch.ElapsedMilliseconds
							Message      = 'Connected'
						}
					} catch {
						if ($_.Exception.InnerException.Message) {
							$Message = $_.Exception.InnerException.Message
						} else {
							$Message = $_.Exception.Message
						}

						[pscustomobject]@{
							ComputerName = $ComputerName
							Port         = $PortNum
							Connected    = $false
							MSec         = $Stopwatch.ElapsedMilliseconds
							Message      = $Message
						}
					}
				}
			} catch {
				if ($_.Exception.InnerException.Message) {
					$Message = $_.Exception.InnerException.Message
				} else {
					$Message = $_.Exception.Message
				}

				[pscustomobject]@{
					ComputerName = $ComputerName
					Port         = $PortNum
					Connected    = $false
					MSec         = $Stopwatch.ElapsedMilliseconds
					Message      = $Message
				}
			} finally {
				if ($TcpClient) {
					try {
						$TcpClient.Close()
						$TcpClient.Dispose()
					} catch {
					}
				}
			}
		}
	}
}
