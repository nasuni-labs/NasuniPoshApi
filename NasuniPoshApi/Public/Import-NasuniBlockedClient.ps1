function Import-NasuniBlockedClient {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-block client IP addresses on
		Nasuni Edge Appliances via the NMC API.

	.DESCRIPTION
		Reads a CSV file and blocks one client IP address per row
		by calling New-NasuniBlockedClient. Required CSV columns
		are filer_serial_number and ip_address.

		Requires NEAs on version 9.9+ and NMCs on version
		22.3+.

	.PARAMETER Path
		Path to the CSV file to import. Required columns:
		filer_serial_number, ip_address.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted. Supply
		this parameter to enable password caching for unattended
		automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and
		letting the password caching system handle credentials
		securely via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER Interactive
		Presents an Out-GridView dialog so you can select which
		rows to process before submission. Requires the Out-GridView
		cmdlet in an interactive Windows desktop PowerShell session
		(Windows PowerShell 5.1 or PowerShell 7 on Windows Desktop).
		Server Core, Nano Server, and headless sessions are not
		supported. If Out-GridView is missing, the command stops with a
		terminating error. Re-run without -Interactive to import without
		a picker.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniBlockedClient `
			-Path ".\Import-NasuniBlockedClient.csv" `
			-NmcHostname nmc.example.com -UserName admin

		Blocks all client IP addresses defined in the CSV.

	.EXAMPLE
		Import-NasuniBlockedClient `
			-Path ".\Import-NasuniBlockedClient.csv" `
			-NmcHostname nmc.example.com -UserName admin `
			-Interactive

		Opens a grid-view picker and processes selected rows.

	.EXAMPLE
		Import-NasuniBlockedClient `
			-Path ".\Import-NasuniBlockedClient.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed blocked client.

	.OUTPUTS
		None.

	.NOTES
		The CSV uses snake_case column names matching the NMC API
		field names expected by New-NasuniBlockedClient. Requires
		NEAs v9.9+ and NMC v22.3+.

	.LINK
		New-NasuniBlockedClient

	.LINK
		Get-NasuniBlockedClient

	.LINK
		Remove-NasuniBlockedClient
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

	$RequiredFields = "filer_serial_number", "ip_address"

	$ProgressStarted = $false

	try {
		$ClientList = Import-Csv $Path
		$ImportedFields = ($ClientList |
			Get-Member -MemberType NoteProperty).Name

		$ImportedFieldsHash = @{}
		foreach ($Field in $ImportedFields) {
			$ImportedFieldsHash[$Field] = $true
		}

		$MissingFields =
			New-Object System.Collections.Generic.List[string]

		foreach ($Field in $RequiredFields) {
			if (-not $ImportedFieldsHash.ContainsKey($Field)) {
				$null = $MissingFields.Add($Field)
			}
		}

		if ($MissingFields.Count -gt 0) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Import blocked client" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		foreach ($Client in $ClientList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Client.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import blocked client" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
		}

		$NewItems =
			New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Client in $ClientList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Client.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member `
						-NotePropertyName $Field.Name `
						-NotePropertyValue $Field.Value
				}
			}

			$null = $NewItems.Add($Parameters)
		}

		if ($Interactive) {
			Assert-ImportInteractiveSupport -Cmdlet $PSCmdlet
			$NewItems = $NewItems |
				Out-GridView `
					-Title "Import-NasuniBlockedClient: Select Clients to Block" `
					-OutputMode Multiple
			Write-ImportInteractiveSelection -SelectedRows @($NewItems) `
				-Count (@($NewItems).Count) -Label 'blocked client'
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewItems | Measure-Object).Count

		foreach ($Client in $NewItems) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage =
				"Blocking '$($Client.ip_address)'"
			$StatusMessage =
				"Client $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportBlockedClient `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$Parameters = @{}
			foreach ($Property in $Client.PSObject.Properties) {
				$Parameters[$Property.Name] = $Property.Value
			}

			$NewClientParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
				ErrorAction          = 'Stop'
			}
			$AllParams = $Parameters + $NewClientParams

			Write-Verbose (
				"Blocking IP '$($Client.ip_address)' on NEA " +
				"'$($Client.filer_serial_number)' " +
				"($Counter of $TotalCount)"
			)
			Write-Debug ($Client | Format-List | Out-String)

			$WhatIfTarget = (
				"IP $($Client.ip_address) on NEA " +
				"$($Client.filer_serial_number)"
			)
			if (-not $PSCmdlet.ShouldProcess(
				$WhatIfTarget, "Block")) {
				continue
			}

			try {
				New-NasuniBlockedClient @AllParams
				$SuccessCount++
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import blocked client" `
					-Context @{
						host = $Client.ip_address
						row  = $Counter
					} `
					-Exception $_
				Write-Error $ErrorMessage
			}
		}

		if ($FailedCount -gt 0) {
			Write-Warning (
				"Import completed with errors: " +
				"$SuccessCount of $TotalCount succeeded, " +
				"$FailedCount failed."
			)
		}
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Import blocked client" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportBlockedClient `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
