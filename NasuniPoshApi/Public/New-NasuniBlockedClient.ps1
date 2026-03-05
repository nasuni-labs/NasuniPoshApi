function New-NasuniBlockedClient {
	<#
	.SYNOPSIS
		Blocks a client IP address on a Nasuni Edge Appliance via
		the NMC API.

	.DESCRIPTION
		Sends a POST request to block a client IP address on the
		specified Nasuni Edge Appliance. The request is
		non-blocking; the NMC returns 202 Accepted and the NEA
		processes the change asynchronously.

		Pipe objects with filer_serial_number and ip_address
		properties for bulk operations. Use
		Import-NasuniBlockedClient for CSV-driven bulk blocking.

		Requires NEAs on version 9.9+ and NMCs on version
		22.3+.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted. Supply
		this parameter to enable password caching for unattended
		automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and
		letting the password caching system handle credentials
		securely via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER IpAddress
		The IP address to block on the NEA.

	.EXAMPLE
		New-NasuniBlockedClient -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-IpAddress '10.0.1.50'

		Blocks the IP address 10.0.1.50 on the specified NEA.

	.EXAMPLE
		$blockedClients | New-NasuniBlockedClient `
			-NmcHostname nmc.example.com -UserName admin

		Blocks multiple IP addresses via pipeline input.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced or
		failed. Without this switch, the function returns as soon as the NMC
		accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Increase for operations that may take longer.
		Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation
		completed, then re-fetches and returns the blocked client
		object.

	.OUTPUTS
		PSCustomObject. The blocked client object when -PassThru
		is specified. None otherwise.

	.NOTES
		Snake_case aliases filer_serial_number and ip_address are
		supported for pipeline and CSV compatibility. Requires
		NEAs v9.9+ and NMC v22.3+.

	.LINK
		Get-NasuniBlockedClient

	.LINK
		Remove-NasuniBlockedClient

	.LINK
		Import-NasuniBlockedClient
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[Alias('ip_address')]
		[string]$IpAddress,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru
	)

	begin {
		if (-not $UserName) {
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString -UserName $UserName
		}
	}

	process {
		try {
			$BodyParameters = @{
				ip_address = $IpAddress
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/blocked-clients/"

			if (-not $PSCmdlet.ShouldProcess(
				"IP $IpAddress on NEA $FilerSerialNumber",
				"Block")) {
				return
			}

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Post'
				Body         = $Body
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Block IP '$IpAddress'"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1039
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.BlockedClient')
						$FilerLookup = Get-FilerLookup -NmcHostname $NmcHostname -UserName $UserName -Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							NmcHostname       = $NmcHostname
							FilerSerialNumber = $FilerSerialNumber
						}
						$Blocked =
							Get-NasuniBlockedClient @GetParams |
							Where-Object {
								$_.ip_address -eq $IpAddress
							}
						Write-Output $Blocked
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: " +
				"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Block client" `
				-Context @{
					filer = $FilerSerialNumber
					ip    = $IpAddress
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
