function Remove-NasuniMessage {
	<#
	.SYNOPSIS
		Clears a failed or synced NMC message.

	.DESCRIPTION
		Deletes one message. A pending message is left in place
		and the command writes an error. Deletion finishes when
		the NMC accepts it. The original failed operation is not
		retried. Pass -Status when you already know it, including
		from Get-NasuniMessage.
	.PARAMETER Id
		Message identifier.

	.PARAMETER MessageStatus
		synced, pending, or failure. When omitted, the command
		reads the message first.

	.PARAMETER PassThru
		Returns $true after a successful deletion.

	.EXAMPLE
		Get-NasuniMessage -NmcHostname nmc.example.com `
			-UserName admin -Status failure |
			Remove-NasuniMessage -NmcHostname nmc.example.com `
				-UserName admin -Confirm:$false

		Clears every failed message. Pending messages are not in
		that list, so they stay.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniMessage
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
		[string]$Id,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('status')]
		[ValidateSet('synced', 'pending', 'failure')]
		[string]$MessageStatus,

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
			$Current = $MessageStatus
			if (-not $Current) {
				$Existing = Get-NasuniMessage -Id $Id `
					-NmcHostname $NmcHostname -UserName $UserName `
					-Password $Password -ErrorAction Stop
				$Current = $Existing.status
			}
			if ($Current -eq 'pending') {
				Write-Error (
					"Message '$Id' is still pending. " +
					"Pending messages cannot be deleted."
				)
				return
			}
			if (-not $PSCmdlet.ShouldProcess(
				"Message $Id", 'Remove')) {
				return
			}
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/messages/$Id/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Delete'
				ErrorAction = 'Stop'
			}
			$null = Invoke-NasuniRestMethod @RestParams
			if ($PassThru) { Write-Output $true }
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Remove message" `
				-Context @{
					nmc = $NmcHostname
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
