function Remove-NasuniBlockedClient {
	<#
	.SYNOPSIS
		Unblocks a client IP address on a Nasuni Edge Appliance
		via the NMC API.

	.DESCRIPTION
		Sends a DELETE request to unblock a client IP address on
		the specified Nasuni Edge Appliance. The request is
		non-blocking; the NMC returns 202 Accepted and the NEA
		processes the change asynchronously. This is a destructive
		operation; the IP address will be unblocked and the client
		will regain access immediately.

		Requires NEAs on version 9.9+ and NMCs on version
		22.3+.

	.PARAMETER UserName
		NMC API user name. If omitted you will be prompted.
		Required for unattended execution so the password-caching
		system can store or retrieve credentials.

	.PARAMETER Password
		NMC API password in plain text. Prefer omitting this
		parameter and letting the password-caching system handle
		credentials securely via DPAPI.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console
		(NMC).

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER IpAddress
		The blocked client IP address to unblock.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Only applies when -Verify or -PassThru is specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		returns $true to the pipeline.

	.EXAMPLE
		Remove-NasuniBlockedClient -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-IpAddress '10.0.1.50'

		Unblocks the IP address 10.0.1.50 on the specified NEA.

	.EXAMPLE
		Get-NasuniBlockedClient -NmcHostname nmc.example.com `
			-UserName admin |
			Where-Object ip_address -EQ '10.0.1.50' |
			Remove-NasuniBlockedClient `
				-NmcHostname nmc.example.com -UserName admin

		Retrieves blocked clients, selects one, and unblocks it.

	.OUTPUTS
		None.

	.NOTES
		Snake_case aliases filer_serial_number and ip_address are
		supported for pipeline compatibility. Requires NEAs
		v9.9+ and NMC v22.3+.

	.LINK
		Get-NasuniBlockedClient

	.LINK
		New-NasuniBlockedClient
	#>
	[CmdletBinding(SupportsShouldProcess = $true,
		ConfirmImpact = 'High')]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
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
			if (-not $PSCmdlet.ShouldProcess(
				"Blocked IP $IpAddress on NEA $FilerSerialNumber",
				"Remove")) {
				return
			}

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/blocked-clients/$IpAddress/"

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Delete'
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Blocked client removal"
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
				-Action "Unblock client" `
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
