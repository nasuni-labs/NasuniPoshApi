function New-NasuniDirectory {
	<#
	.SYNOPSIS
		Creates a directory path on an NTFS-compatible volume.

	.DESCRIPTION
		Asks the Edge Appliance to create a folder path. Use this
		on NTFS-compatible volumes, on Edge Appliance 8.5 or later.
		The path is from the volume root. A missing leading slash
		is added. Backslashes are stored as forward slashes.
	.PARAMETER VolumeGuid
		Volume that will hold the directory.

	.PARAMETER FilerSerialNumber
		Edge Appliance that creates the directory.

	.PARAMETER Path
		Directory path from the volume root. A missing leading
		slash is added.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		New-NasuniDirectory -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial -Path '/projects/2026' `
			-Verify

		Creates /projects/2026 and waits until the appliance finishes.

	.EXAMPLE
		Get-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin |
			Where-Object { $_.name -eq 'Projects' } |
			New-NasuniDirectory -NmcHostname nmc.example.com `
				-UserName admin -FilerSerialNumber $Serial `
				-Path '/projects/2026' -Verify

		Creates /projects/2026. The volume GUID comes from
		the pipeline.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniKnownPath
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
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[string]$Path,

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
			# The OpenAPI text says the path should start with /.
			$DirPath = ($Path -replace '\\', '/')
			if ($DirPath -and -not $DirPath.StartsWith('/')) {
				$DirPath = '/' + $DirPath
			}
			if (-not $PSCmdlet.ShouldProcess(
				"Directory $DirPath on volume $VolumeGuid",
				'Create')) {
				return
			}
			$BodyObject = @{ path = $DirPath }
			$Body = ConvertTo-Json -InputObject $BodyObject
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/make-dir-path/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Post'
				Body        = $Body
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Create directory"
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
				-Action "Create directory" `
				-Context @{
					nmc = $NmcHostname
					vol = $VolumeGuid
					path = $Path
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
