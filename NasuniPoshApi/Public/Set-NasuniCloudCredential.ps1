function Set-NasuniCloudCredential {
	<#
	.SYNOPSIS
		Updates properties of a Nasuni cloud credential on a
		specific Nasuni Edge Appliance (NEA) via the NMC API.

	.DESCRIPTION
		Sends a PATCH request to update any combination of cloud
		credential settings including name, account, hostname,
		secret, and note. Only parameters that are explicitly
		supplied are included in the request body.

		Pipe cloud credential objects from
		Get-NasuniCloudCredential to populate the CredentialUuid
		and FilerSerialNumber parameters automatically. Use
		-PassThru to return the updated credential object for
		further pipeline processing.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted
		interactively, but supplying this parameter enables
		credential caching for unattended automation.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead of a
		plain-text value.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER CredentialUuid
		The UUID of the target cloud credential.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER Name
		New name for the cloud credential.

	.PARAMETER Account
		Cloud account identifier (e.g. storage account name).

	.PARAMETER Hostname
		Cloud provider hostname or endpoint URL.

	.PARAMETER Secret
		Cloud credential secret or access key.

	.PARAMETER Note
		Free-text note to associate with the credential.

	.PARAMETER SkipValidation
		When $true, skip credential validation on the NEA.

	.PARAMETER NoVerify
		Skips polling the NMC message endpoint for confirmation. By default,
		all changes are verified by polling until synced or failure. Use
		this switch when speed is preferred over per-item confirmation.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Increase for operations that may take longer.
		Ignored when -NoVerify is specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint and, once synced, re-fetches
		and returns the updated cloud credential object.

	.EXAMPLE
		Set-NasuniCloudCredential `
			-NmcHostname nmc.example.com -UserName admin `
			-CredentialUuid 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx' `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Name "Updated Credential" -PassThru

		Renames a cloud credential and returns the updated object.

	.EXAMPLE
		Get-NasuniCloudCredential `
			-NmcHostname nmc.example.com -UserName admin `
			-CredentialUuid 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx' |
			Set-NasuniCloudCredential `
				-NmcHostname nmc.example.com -UserName admin `
				-Note "Rotated on $(Get-Date -Format yyyy-MM-dd)"

		Adds a rotation note to a cloud credential across all
		NEAs returned by the Get query.

	.OUTPUTS
		PSCustomObject
		The updated cloud credential object when -PassThru is
		specified; otherwise no output.

	.NOTES
		Snake_case aliases are provided for backward
		compatibility: cred_uuid, filer_serial_number,
		skip_validation.

	.LINK
		Get-NasuniCloudCredential

	.LINK
		Export-NasuniCloudCredential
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
		[Alias('cred_uuid')]
		[string]$CredentialUuid,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Name,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Account,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Hostname,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Secret,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Note,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('skip_validation')]
		[bool]$SkipValidation,

		[switch]$NoVerify,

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

			$FieldMap = @{
				Name           = 'name'
				Account        = 'account'
				Hostname       = 'hostname'
				Secret         = 'secret'
				Note           = 'note'
				SkipValidation = 'skip_validation'
			}

			foreach ($Param in $FieldMap.GetEnumerator()) {
				if ($PSBoundParameters.ContainsKey($Param.Key)) {
					$BodyParameters[$Param.Value] =
						$PSBoundParameters[$Param.Key]
				}
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/account/" +
				"cloud-credentials/$CredentialUuid/" +
				"filers/$FilerSerialNumber/"

			if (-not $PSCmdlet.ShouldProcess(
				"cloud credential $CredentialUuid on NEA $FilerSerialNumber",
				"Update")) {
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

			if (-not $NoVerify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Cloud credential update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 1024
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.CloudCredential')
						$FilerLookup = Get-FilerLookup `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						Write-Verbose "Getting info on updated cloud credential..."
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							NmcHostname       = $NmcHostname
							CredentialUuid    = $CredentialUuid
							FilerSerialNumber = $FilerSerialNumber
						}
						$Credential = Get-NasuniCloudCredential @GetParams
						Write-Output $Credential
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: " +
				"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Set cloud credential" `
				-Context @{ cred = $CredentialUuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
