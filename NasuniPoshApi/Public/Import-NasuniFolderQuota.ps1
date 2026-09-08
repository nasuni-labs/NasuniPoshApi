function Import-NasuniFolderQuota {
	<#
	.SYNOPSIS
		Imports a CSV file to bulk-create folder quotas in a Nasuni Management Console.

	.DESCRIPTION
		Reads a CSV file and creates one Nasuni folder quota per row by calling
		New-NasuniFolderQuota. A sample Import-NasuniFolderQuota.csv file is included
		with NasuniPoshApi.

	.PARAMETER Path
		Path to the CSV file to import. Required columns: volume_guid, path,
		limit. Optional columns: email, type. See the sample CSV for details.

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
		Presents an Out-GridView dialog so you can select which quotas to create
		before submission. Requires the Out-GridView cmdlet in an
		interactive Windows desktop PowerShell session (Windows PowerShell
		5.1 or PowerShell 7 on Windows Desktop). Server Core, Nano Server,
		and headless sessions are not supported. If Out-GridView is missing,
		the command stops with a terminating error. Re-run without
		-Interactive to import without a picker.

	.PARAMETER PassThru
		Returns the newly created folder quota object for each row.

	.PARAMETER Verify
		Polls the message endpoint for each imported item until confirmed
		synced or failed. Without this switch, items are submitted without
		waiting for confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm each operation.
		Default is 600. Ignored when -Verify is not specified.

	.EXAMPLE
		Import-NasuniFolderQuota -Path ".\Import-NasuniFolderQuota.csv" `
			-NmcHostname nmc.example.com -UserName admin

		Creates all folder quotas defined in the CSV.

	.EXAMPLE
		Import-NasuniFolderQuota -Path ".\Import-NasuniFolderQuota.csv" `
			-NmcHostname nmc.example.com -UserName admin `
			-Interactive -PassThru

		Opens a grid-view picker and returns each created quota object.

	.EXAMPLE
		Import-NasuniFolderQuota -Path ".\Import-NasuniFolderQuota.csv" `
			-NmcHostname nmc.example.com -UserName admin -ErrorAction Inquire

		Prompts for Abort/Ignore on each failed quota.

	.OUTPUTS
		PSCustomObject. When -PassThru is specified, outputs each newly created
		folder quota.

	.NOTES
		The sample CSV uses snake_case column names to match the NMC API field
		names expected by New-NasuniFolderQuota.

	.LINK
		New-NasuniFolderQuota

	.LINK
		Import-NasuniNfsExport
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

		[switch]$PassThru,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	$RequiredFields = "volume_guid", "path", "limit"

	$ProgressStarted = $false

	try {
		$QuotaList = Import-Csv $Path
		$ImportedFields = ($QuotaList | Get-Member -MemberType NoteProperty).Name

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
				-Action "Import folder quota" `
				-Context @{
					path   = $Path
					reason = "Missing fields: $($MissingFields -join ', ')"
				}
			Write-Error $ErrorMsg
			return
		}

		foreach ($Quota in $QuotaList) {
			foreach ($Field in $RequiredFields) {
				if ([string]($Quota.$Field).Trim() -eq "") {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Import folder quota" `
						-Context @{
							path   = $Path
							reason = "Required field '$Field' is blank"
						}
					Write-Error $ErrorMsg
					return
				}
			}
		}

		$NewQuotas = New-Object System.Collections.Generic.List[PSCustomObject]

		foreach ($Quota in $QuotaList) {
			$Parameters = [PSCustomObject]@{}

			foreach ($Field in $Quota.PSObject.Properties) {
				if ("$($Field.Value)".Trim() -ne "") {
					$Parameters | Add-Member -NotePropertyName $Field.Name -NotePropertyValue $Field.Value
				}
			}

			$null = $NewQuotas.Add($Parameters)
		}

		if ($Interactive) {
			Assert-ImportInteractiveSupport -Cmdlet $PSCmdlet
			$NewQuotas = $NewQuotas |
				Out-GridView -Title "Import-NasuniFolderQuota: Select Quotas to Create" -OutputMode Multiple
			Write-ImportInteractiveSelection -SelectedRows @($NewQuotas) `
				-Count (@($NewQuotas).Count) -Label 'folder quota'
		}

		$Counter = 0
		$SuccessCount = 0
		$FailedCount = 0
		$TotalCount = ($NewQuotas | Measure-Object).Count

		foreach ($Quota in $NewQuotas) {
			$Counter++

			$PercentComplete = ($Counter / $TotalCount) * 100
			$ActivityMessage = "Creating quota on '$($Quota.path)'"
			$StatusMessage = "Quota $Counter of $TotalCount"
			Write-Progress `
				-Id $script:ProgressIds.ImportFolderQuota `
				-Activity $ActivityMessage `
				-Status $StatusMessage `
				-PercentComplete $PercentComplete
			$ProgressStarted = $true

			$Parameters = @{}
			foreach ($Property in $Quota.PSObject.Properties) {
				$Parameters[$Property.Name] = $Property.Value
			}

			$NewQuotaParams = @{
				NmcHostname          = $NmcHostname
				UserName             = $UserName
				Password             = $Password
				PassThru             = $PassThru
				Verify               = $Verify
				VerifyTimeoutSeconds = $VerifyTimeoutSeconds
				ErrorAction          = 'Stop'
			}
			$AllParams = $Parameters + $NewQuotaParams

			Write-Verbose (
				"Creating folder quota on path " +
				"'$($Quota.path)' ($Counter of $TotalCount)"
			)
			Write-Debug ($Quota | Format-List | Out-String)

			$WhatIfTarget = (
				"Folder quota on volume " +
				"$($Quota.volume_guid), path $($Quota.path)"
			)
			if (-not $PSCmdlet.ShouldProcess($WhatIfTarget, "Create")) {
				continue
			}

			try {
				$NewQuota = New-NasuniFolderQuota @AllParams
				$SuccessCount++

				if ($PassThru) {
					Write-Output $NewQuota
				}
			} catch {
				$FailedCount++
				Write-Debug (
					"$($MyInvocation.MyCommand.Name): " +
					"An error has occurred: $($_.Exception.Message)"
				)
				$ErrorMessage = Format-ErrorMessage `
					-Action "Import folder quota" `
					-Context @{
						path = $Quota.path
						row  = $Counter
					} `
					-Exception $_
				Write-Error $ErrorMessage
			}
		}

		if ($NewQuotas) {
			Write-Progress `
				-Id $script:ProgressIds.ImportFolderQuota `
				-Activity $ActivityMessage `
				-Completed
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
			-Action "Import folder quota" `
			-Context @{ path = $Path } `
			-Exception $_
		Write-Error $ErrorMessage
	} finally {
		if ($ProgressStarted) {
			Write-Progress `
				-Id $script:ProgressIds.ImportFolderQuota `
				-Activity $ActivityMessage `
				-Completed
		}
	}
}
