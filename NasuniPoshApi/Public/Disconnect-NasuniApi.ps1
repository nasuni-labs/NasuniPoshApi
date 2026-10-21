function Disconnect-NasuniApi {
	<#
	.SYNOPSIS
		Signs out of the NMC API and drops the cached token.

	.DESCRIPTION
		Sends a logout for the current NMC session, then removes
		the cached NMC token for that host. If logout fails, the
		cached token stays so a later call can still refresh it.
		Clear-NasuniPoshApiTokenCache remains the local-only clear.
	.PARAMETER PassThru
		Returns $true after the NMC accepts the logout.

	.EXAMPLE
		Disconnect-NasuniApi -NmcHostname nmc.example.com `
			-UserName admin

		Signs out and drops the cached token for that NMC.

	.EXAMPLE
		'nmc.example.com', 'nmc2.example.com' |
			ForEach-Object {
				Disconnect-NasuniApi -NmcHostname $_ `
					-UserName admin
			}

		Signs out of each console. This command has no
		pipeline parameters, so the host is passed in the loop.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Clear-NasuniPoshApiTokenCache
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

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
				"NMC session on $NmcHostname", 'Disconnect')) {
				return
			}
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/auth/logout/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Post'
				ErrorAction = 'Stop'
			}
			$null = Invoke-NasuniRestMethod @RestParams
			Clear-NasuniPoshApiTokenCache -Hostname $NmcHostname -Type NMC
			if ($PassThru) { Write-Output $true }
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Disconnect API" `
				-Context @{
					nmc = $NmcHostname
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
