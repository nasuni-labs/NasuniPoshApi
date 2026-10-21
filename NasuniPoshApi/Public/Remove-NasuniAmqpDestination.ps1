function Remove-NasuniAmqpDestination {
	<#
	.SYNOPSIS
		Removes an AMQP audit destination.

	.DESCRIPTION
		Deletes one audit destination from an Edge Appliance
		8.5 or later. The appliance applies the deletion after
		the NMC accepts it.
	.PARAMETER FilerSerialNumber
		Edge Appliance that owns the destination.

	.PARAMETER Name
		Destination name to remove.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		Get-NasuniAmqpDestination -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial |
			Remove-NasuniAmqpDestination -NmcHostname nmc.example.com `
				-UserName admin -Confirm:$false

		Removes each destination returned by the list.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniAmqpDestination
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
		[string]$Name,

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
				"AMQP destination $Name on NEA $FilerSerialNumber",
				'Remove')) {
				return
			}
			$Encoded = [uri]::EscapeDataString($Name)
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/amqp-audit-destinations/$Encoded"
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
					Action           = "Remove AMQP destination"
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
				-Action "Remove AMQP destination" `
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
