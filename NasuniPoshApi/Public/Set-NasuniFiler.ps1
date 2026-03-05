function Set-NasuniFiler {
	<#
	.SYNOPSIS
		Updates properties of a Nasuni Edge Appliance (NEA) via
		the NMC API.

	.DESCRIPTION
		Sends a PATCH request to update NEA settings. The
		primary updatable field is the NEA description. The
		escrow passphrase can also be set. Only parameters that
		are explicitly supplied are included in the request body.

		Pipe NEA objects from Get-NasuniFiler to populate the
		FilerSerialNumber parameter automatically. Use -PassThru
		to return the updated NEA object.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted.
		Supply this parameter to enable password caching for
		unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER Description
		New description for the NEA.

	.PARAMETER EscrowPassphrase
		New escrow passphrase for the NEA. Set to $null to
		clear the passphrase.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation
		completed (synced), then returns the updated NEA object.

	.EXAMPLE
		Get-NasuniFiler -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 |
			Set-NasuniFiler -NmcHostname nmc.example.com `
				-UserName admin `
				-Description "NYC Office Primary"

		Updates the description of the specified NEA.

	.EXAMPLE
		Set-NasuniFiler -NmcHostname nmc.example.com `
			-UserName admin `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-Description "London Office" -PassThru

		Updates the description and returns the updated NEA
		object.

	.OUTPUTS
		PSCustomObject
		The updated NEA object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case alias filer_serial_number matches the API
		property name for pipeline binding.

	.LINK
		Get-NasuniFiler

	.LINK
		Export-NasuniFiler
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[Alias('filer_serial_number', 'serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Description,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('escrow_passphrase')]
		[AllowNull()]
		[string]$EscrowPassphrase,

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
			$BodyParameters = @{}

			if ($PSBoundParameters.ContainsKey('Description')) {
				$BodyParameters['description'] = $Description
			}

			if ($PSBoundParameters.ContainsKey('EscrowPassphrase')) {
				$Settings = @{
					escrow_passphrase = $EscrowPassphrase
				}
				$BodyParameters['settings'] = $Settings
			}

			if ($BodyParameters.Count -eq 0) {
				Write-Warning (
					"No updatable properties specified " +
					"for NEA '$FilerSerialNumber'."
				)
				return
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters `
				-Depth 3

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)" +
				"/filers/$FilerSerialNumber/"

			if (-not $PSCmdlet.ShouldProcess(
				"NEA $FilerSerialNumber", "Update")) {
				return
			}

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Patch'
				Body         = $Body
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "NEA '$FilerSerialNumber' update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 2424
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					Write-Verbose (
						"Getting info on updated NEA..."
					)
					$GetParams = @{
						UserName          = $UserName
						Password          = $Password
						NmcHostname       = $NmcHostname
						FilerSerialNumber = $FilerSerialNumber
					}
					$Filer = Get-NasuniFiler @GetParams

					Update-FilerLookupCacheEntry `
						-NmcHostname $NmcHostname `
						-FilerSerialNumber $FilerSerialNumber `
						-FilerObject $Filer

					Write-Output $Filer
				}
			} else {
				Clear-FilerLookupCache `
					-NmcHostname $NmcHostname `
					-FilerSerialNumber $FilerSerialNumber
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: " +
				"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Set NEA" `
				-Context @{
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
