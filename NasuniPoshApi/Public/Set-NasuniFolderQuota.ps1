function Set-NasuniFolderQuota {
	<#
	.SYNOPSIS
		Updates properties of an existing Nasuni folder quota via
		the NMC API.

	.DESCRIPTION
		Sends a PATCH request to update a folder quota's limit or
		e-mail notification address. Only parameters that are
		explicitly supplied are included in the request body.

		Pipe quota objects from Get-NasuniFolderQuota to populate
		the VolumeGuid and Id parameters automatically. Use
		-PassThru to return the updated quota object for further
		pipeline processing.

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

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume.

	.PARAMETER Id
		The numeric ID of the target folder quota.

	.PARAMETER QuotaLimit
		The new quota limit in bytes.

	.PARAMETER Email
		An e-mail address to receive quota notifications.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		re-fetches and returns the updated object.

	.EXAMPLE
		Get-NasuniFolderQuota -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' |
			Where-Object path -EQ '/Data/Projects' |
			Set-NasuniFolderQuota -NmcHostname nmc.example.com `
				-UserName admin -QuotaLimit 2199023255552

		Doubles the quota on the /Data/Projects folder to 2 TB.

	.EXAMPLE
		Set-NasuniFolderQuota -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-Id 15 -Email 'alerts@example.com' -PassThru

		Updates the notification e-mail on quota ID 15 and returns
		the updated quota object.

	.OUTPUTS
		PSCustomObject
		The updated folder quota object when -PassThru is
		specified; otherwise no output.

	.NOTES
		Snake_case aliases are provided for backward
		compatibility: volume_guid, limit, email.

	.LINK
		Get-NasuniFolderQuota

	.LINK
		New-NasuniFolderQuota

	.LINK
		Remove-NasuniFolderQuota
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
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[string]$Id,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('limit')]
		[long]$QuotaLimit,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Email,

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

			$FieldMap = @{
				QuotaLimit = 'limit'
				Email      = 'email'
			}

			foreach ($Param in $FieldMap.GetEnumerator()) {
				if ($PSBoundParameters.ContainsKey($Param.Key)) {
					$Value = $PSBoundParameters[$Param.Key]
					if ($Param.Key -eq 'Email' -and
						[string]::IsNullOrWhiteSpace($Value)) {
						continue
					}
					$BodyParameters[$Param.Value] = $Value
				}
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/folder-quotas/$Id/"

			if (-not $PSCmdlet.ShouldProcess(
				"Folder quota $Id on volume $VolumeGuid",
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

			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Folder quota update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 1027
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.FolderQuota')
						$FilerLookup = Get-FilerLookup `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						Write-Verbose "Getting info on updated folder quota..."
						$GetParams = @{
							UserName     = $UserName
							Password     = $Password
							NmcHostname  = $NmcHostname
							VolumeGuid   = $VolumeGuid
							Id           = $Id
						}
						$Quota = Get-NasuniFolderQuota @GetParams
						Write-Output $Quota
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
				-Action "Set folder quota" `
				-Context @{ id = $Id; vol = $VolumeGuid } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
