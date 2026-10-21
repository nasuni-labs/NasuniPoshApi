function New-NasuniBlockedIpAddress {
	<#
	.SYNOPSIS
		Block an IP address on an Edge Appliance.

	.DESCRIPTION
		Block one IP address as a source. This is separate from
		blocked clients. Requires Edge 9.9 and NMC 25.2 or later.
	.PARAMETER FilerSerialNumber
		Edge Appliance to update.

	.PARAMETER BlockedIp
		IP address to block.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		New-NasuniBlockedIpAddress -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial `
			-BlockedIp '192.0.2.1' -Verify

		Blocks the IP address and waits for the appliance.

	.EXAMPLE
		[PSCustomObject]@{
			filer_serial_number = $Serial
			ip_address = '192.0.2.10'
		} | New-NasuniBlockedIpAddress `
			-NmcHostname nmc.example.com -UserName admin -Verify

		Blocks that address. The appliance serial and the address
		come from the pipeline.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniBlockedIpAddress
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true, ValueFromPipeline = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('blocked_ip', 'ip_address')]
		[string]$BlockedIp,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru
	)

	begin {
		if (-not $UserName) {
			$Saved = Get-Password -SavePassword `
				-ApplicationName "NasuniPoshApi"
			$UserName = $Saved.UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString `
				-UserName $UserName
		}
	}

	process {
		try {
			if (-not $PSCmdlet.ShouldProcess(
				"IP address $BlockedIp on NEA $FilerSerialNumber",
				'Block')) {
				return
			}
			$Encoded = [uri]::EscapeDataString($BlockedIp)
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/blocked-sources/ip-addresses/$Encoded/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Put'
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Block IP address"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams
				if ($PassThru -and $SyncResult) {
					Write-Output $true
				}
			}
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Block IP address" `
				-Context @{
					nmc = $NmcHostname
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
