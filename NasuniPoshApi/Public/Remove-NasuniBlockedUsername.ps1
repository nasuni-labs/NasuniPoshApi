function Remove-NasuniBlockedUsername {
	<#
	.SYNOPSIS
		Unblock a username on an Edge Appliance.

	.DESCRIPTION
		Unblock one username as a source. This is separate from
		blocked clients. Requires Edge 10.1 and NMC 25.2 or later.
	.PARAMETER FilerSerialNumber
		Edge Appliance to update.

	.PARAMETER BlockedUsername
		Username to unblock.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		Remove-NasuniBlockedUsername -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial `
			-BlockedUsername 'CONTOSO\sample' -Verify

		Unblocks the username and waits for the appliance.

	.EXAMPLE
		Get-NasuniBlockedUsername -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial |
			ForEach-Object {
				[PSCustomObject]@{
					filer_serial_number = $_.filer_serial_number
					blocked_username = $_.username
				}
			} |
			Remove-NasuniBlockedUsername `
				-NmcHostname nmc.example.com -UserName admin `
				-Confirm:$false -Verify

		Unblocks every source username on that appliance.
		The list property username is not a pipeline alias.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniBlockedUsername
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

		[Parameter(Mandatory = $true, ValueFromPipeline = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('blocked_username')]
		[string]$BlockedUsername,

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
				"username $BlockedUsername on NEA $FilerSerialNumber",
				'Unblock')) {
				return
			}
			$Encoded = [uri]::EscapeDataString($BlockedUsername)
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/blocked-sources/usernames/$Encoded/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Delete'
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Unblock username"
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
				-Action "Unblock username" `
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
