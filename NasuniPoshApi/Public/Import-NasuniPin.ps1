function Import-NasuniPin {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-configure pinned folders in a Nasuni Management
		Console.

	.DESCRIPTION
		Reads a CSV file and creates one pinned-folder entry per row by calling
		Set-NasuniPin. Each row must specify the volume GUID, Nasuni Edge Appliance (NEA) serial number,
		and path. An optional mode column controls whether metadata only or data
		and metadata are pinned. The operation starts an asynchronous job on each
		Edge Appliance; monitor progress via NMC alerts.

	.PARAMETER Path
		Path to the CSV file to import. Required columns: volume_guid,
		filer_serial_number, path. Optional column: mode (metadata or
		metadata_and_data; defaults to metadata when omitted).

	.PARAMETER UserName
		NMC API username. If omitted, you will be prompted interactively. Supply
		this parameter to enable password caching and unattended automation.

	.PARAMETER Password
		NMC API password. If omitted and UserName is specified, the cached
		credential is used. Avoid passing plain-text passwords in scripts; rely
		on the DPAPI-backed password cache instead.

	.PARAMETER NmcHostname
		The Nasuni Management Console hostname or IP address.

	.PARAMETER Interactive
		Presents an Out-GridView dialog so you can select which pins to create
		before submission. Requires the Out-GridView cmdlet in an
		interactive Windows desktop PowerShell session (Windows PowerShell
		5.1 or PowerShell 7 on Windows Desktop). Server Core, Nano Server,
		and headless sessions are not supported. If Out-GridView is missing,
		the command stops with a terminating error. Re-run without
		-Interactive to import without a picker.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniPin -Path ".\Import-NasuniPin.csv" `
			-NmcHostname nmc.example.com -UserName admin

		Pins all folders defined in the CSV on the specified NMC.

	.EXAMPLE
		Import-NasuniPin -Path ".\Import-NasuniPin.csv" `
			-NmcHostname nmc.example.com -UserName admin `
			-Interactive

		Opens a grid-view picker so you can select which pins to create.

	.EXAMPLE
		Import-NasuniPin -Path ".\Import-NasuniPin.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed pin.

	.OUTPUTS
		None.

	.NOTES
		The CSV uses snake_case column names (volume_guid, filer_serial_number,
		path, mode) to match the NMC API field names expected by Set-NasuniPin.

	.LINK
		Set-NasuniPin

	.LINK
		Export-NasuniPin
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1, Mandatory = $true)]
		[string]$Path,

		[Parameter(Position = 2)]
		[string]$UserName,

		[Parameter(Position = 3)]
		[string]$Password,

		[Parameter(Position = 4, Mandatory = $true)]
		[string]$NmcHostname,

		[switch]$Interactive,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	$RequiredFields = "volume_guid", "filer_serial_number", "path"

	$ProgressStarted = $false

	try {
		$PinList = Import-Csv $Path
		$ImportedFields = ($PinList | Get-Member -MemberType NoteProperty).Name

		$ImportedFieldsHash = @{}
		foreach ($Field in $ImportedFields) {
			$ImportedFieldsHash[$Field] = $true
		}

		$MissingFields = New-Object System.Collections.Generic.List[string]

		foreach ($Field in $RequiredFields) {
			if (-not $ImportedFieldsHash.ContainsKey($Field)) {
				$null = $MissingFields.Add($Field)
			}
		}

		if ($MissingFields.Count -gt 0) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Import pin" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		foreach ($Pin in $PinList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Pin.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import pin" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
		}

		$NewPins = New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Pin in $PinList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Pin.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member -NotePropertyName $Field.Name -NotePropertyValue $Field.Value
				}
			}

			$null = $NewPins.Add($Parameters)
		}

		if ($Interactive) {
			Assert-ImportInteractiveSupport -Cmdlet $PSCmdlet
			$NewPins = $NewPins |
				Out-GridView -Title "Import-NasuniPin: Select Pins to Create" -OutputMode Multiple
			Write-ImportInteractiveSelection -SelectedRows @($NewPins) `
				-Count (@($NewPins).Count) -Label 'pin'
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewPins | Measure-Object).Count

		foreach ($Pin in $NewPins) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage = "Pinning '$($Pin.path)'"
			$StatusMessage = "Pin $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportPin `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$Parameters = @{}
			foreach ($Property in $Pin.PSObject.Properties) {
				$Parameters[$Property.Name] = $Property.Value
			}

			$SetPinParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
				ErrorAction          = 'Stop'
			}
			$AllParams = $Parameters + $SetPinParams

			Write-Verbose (
				"Setting pin for path '$($Pin.path)' on volume " +
				"'$($Pin.volume_guid)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Pin | Format-List | Out-String)

			$WhatIfTarget = (
				"pin on volume $($Pin.volume_guid), " +
				"NEA $($Pin.filer_serial_number), " +
				"path $($Pin.path)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, "Set")) {
				continue
			}

			try {
				$null = Set-NasuniPin @AllParams
				$SuccessCount++
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import pin" `
					-Context @{
						path = $Pin.path
						row  = $Counter
					} `
					-Exception $_
				Write-Error $ErrorMessage
			}
		}

		if ($FailedCount -gt 0) {
			Write-Warning ("Import completed with errors: " +
				"$SuccessCount of $TotalCount succeeded, $FailedCount failed.")
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Import pin" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportPin `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
