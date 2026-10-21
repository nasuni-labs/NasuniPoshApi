function Start-NasuniSnapshot {
	<#
	.SYNOPSIS
		Starts a snapshot, or reports that one is already running.

	.DESCRIPTION
		Asks one Edge Appliance to snapshot one volume. When the
		NMC accepts the request, started is true. When a snapshot
		is already running, the command still returns and sets
		already_in_progress to true. Other errors stop the command.
		-Verify waits only after a snapshot was accepted.
	.PARAMETER VolumeGuid
		Volume to snapshot.

	.PARAMETER FilerSerialNumber
		Edge Appliance that takes the snapshot.

	.PARAMETER Verify
		Waits until the snapshot message finishes. Has no effect
		when a snapshot is already running.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for an accepted snapshot the same way -Verify does.
		The command always returns the request state.

	.EXAMPLE
		$State = Start-NasuniSnapshot -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid `
			-FilerSerialNumber $Serial
		if ($State.already_in_progress) {
			Write-Host "A snapshot is already running."
		}

		Starts a snapshot, or tells you one is already in progress.

	.EXAMPLE
		Get-NasuniVolume -NmcHostname nmc.example.com `
			-UserName admin |
			Start-NasuniSnapshot -NmcHostname nmc.example.com `
				-UserName admin -FilerSerialNumber $Serial

		Starts a snapshot for each volume on that appliance.

	.OUTPUTS

		Nasuni.SnapshotRequest. started and already_in_progress.

	.LINK

		Get-NasuniSnapshot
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
				"Snapshot of volume $VolumeGuid on NEA $FilerSerialNumber",
				'Start')) {
				return
			}
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/snapshots/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Post'
				ErrorAction = 'Stop'
			}
			$Started = $false
			$Already = $false
			$Response = $null
			try {
				$Response = Invoke-NasuniRestMethod @RestParams
				$Started = $true
			} catch {
				$Code = Get-ErrorHttpStatusCode $_
				if ($Code -eq 409) {
					$Already = $true
				} else {
					throw
				}
			}
			if ($Started -and ($Verify -or $PassThru)) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Start snapshot"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$null = Wait-ApiResult @WaitParams
			}
			$Result = New-Object PSObject
			$Result | Add-Member -NotePropertyName volume_guid `
				-NotePropertyValue $VolumeGuid
			$Result | Add-Member -NotePropertyName filer_serial_number `
				-NotePropertyValue $FilerSerialNumber
			$Result | Add-Member -NotePropertyName started `
				-NotePropertyValue $Started
			$Result | Add-Member -NotePropertyName already_in_progress `
				-NotePropertyValue $Already
			$Result.PSObject.TypeNames.Insert(0, 'Nasuni.SnapshotRequest')
			Write-Output $Result
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Start snapshot" `
				-Context @{
					nmc = $NmcHostname
					vol = $VolumeGuid
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
