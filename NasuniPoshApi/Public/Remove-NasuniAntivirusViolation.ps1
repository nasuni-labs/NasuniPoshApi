function Remove-NasuniAntivirusViolation {
	<#
	.SYNOPSIS
		Removes or ignores an antivirus violation on a Nasuni
		volume via the NMC API.

	.DESCRIPTION
		Issues a DELETE request to either delete the infected file
		or ignore the antivirus violation on the specified Nasuni
		volume and Edge Appliance. The desired action is passed as
		a query parameter. This is a destructive operation when the
		"delete_file" action is used; the infected file will be
		permanently removed.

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

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER Id
		The numeric ID of the antivirus violation to act on.
		Retrieve via Get-NasuniAntivirusViolation.

	.PARAMETER Action
		The action to take on the violation. Valid values:
		delete_file (permanently deletes the infected file) or
		ignore_violation (marks the violation as ignored).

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
		Get-NasuniAntivirusViolation -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 |
			Remove-NasuniAntivirusViolation `
				-NmcHostname nmc.example.com `
				-UserName admin -Action ignore_violation

		Ignores all antivirus violations for the specified volume.

	.EXAMPLE
		Remove-NasuniAntivirusViolation -UserName admin `
			-NmcHostname nmc.example.com `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-Id 42 -Action delete_file

		Deletes the infected file for violation ID 42.

	.OUTPUTS
		None.

	.NOTES
		Snake_case aliases volume_guid and filer_serial_number match API property names for pipeline binding.

	.LINK
		Get-NasuniAntivirusViolation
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

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[int]$Id,

		[Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[ValidateSet("delete_file", "ignore_violation")]
		[string]$Action,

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
				"antivirus violation $Id on volume $VolumeGuid (action: $Action)",
				"Remove")) {
				return
			}

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/" +
				"antivirus-violations/$Id/?action=$Action"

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
					Action           = "Antivirus violation removal"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1031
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
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Remove antivirus violation" `
				-Context @{ id = $Id; vol = $VolumeGuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
