function New-NasuniVolume {
	<#
	.SYNOPSIS
		Creates a new volume on a Nasuni Edge Appliance via the NMC API.

	.DESCRIPTION
		Creates a new Nasuni volume for a specified Edge Appliance using the Nasuni
		Management Console (NMC) API. Supports configuring cloud provider, protocols,
		permissions policy, authentication, and encryption key options. Use -PassThru
		to retrieve the newly created volume object. For bulk volume creation from CSV
		files, use Import-NasuniVolume instead.

	.PARAMETER UserName
		NMC API username. Defaults to cached credentials via Get-Password. Required for
		unattended automation to enable password caching.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and using -UserName with the
		password caching system, which secures passwords via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find via
		Get-NasuniFiler.

	.PARAMETER Name
		The name of the volume. Maximum 25 characters.

	.PARAMETER PermissionsPolicy
		The permissions policy for the volume. PUBLICMODE60 = Public,
		NTFS60 = NTFS Compatible, NTFSONLY710 = NTFS Exclusive,
		NTFSMP = NTFS Multiprotocol (NMC 25.3+ / Edge 10.2+),
		MODEBITS60 = Unix/NFS Mode Bits, POSIX60 = POSIX.

	.PARAMETER AuthenticatedAccess
		Authenticated access mode. $true = Active Directory, $false = Public.
		Defaults to $true.

	.PARAMETER CreateNewKey
		Create a new encryption key. When omitted, you must supply KeyName.

	.PARAMETER Protocols
		The protocol to enable: CIFS or NFS. Defaults to CIFS.

	.PARAMETER CredUuid
		Cloud credential UUID. List available credentials using
		Get-NasuniCloudCredential. Provide the cred_uuid value.
		You can specify either -CredUuid or -CredName (or both).

	.PARAMETER CredName
		Cloud credential display name. When provided, the module
		calls Get-NasuniCloudCredential to resolve the name to a
		cred_uuid, filtered by -ProviderShortName. If both
		-CredName and -CredUuid are specified, the resolved UUID
		must match the provided UUID or an error is raised.

	.PARAMETER ProviderShortName
		The cloud storage provider identifier used by the NMC API.
		Valid values: 'amazons3', 'azure', 'cleversafe', 'hcp',
		'ibmcos', 'vipr', 'googles3'. The API derives the full
		provider display name from this value automatically.

	.PARAMETER Location
		Provider location (region) for the volume. Required for Amazon S3
		(e.g., 'us-east-1') and Google (e.g., 'US-EAST1'). Optional for
		Azure; defaults to 'US' when omitted because Azure location codes
		are syntactically required by the API but functionally irrelevant
		- the actual storage location is determined by the Azure Storage
		Account in the credential, not by this field. Azure uses
		Nasuni-proprietary UPPERCASE codes, not standard Azure region
		names. The module auto-uppercases the value for Azure and Google.
		Omit for HCP; the API derives it from the credential. Use 'None'
		for on-premises S3-compatible providers.

	.PARAMETER StorageClass
		Google Cloud Storage class for the volume. Required when
		ProviderShortName is 'googles3'. Ignored for other providers.
		Valid values: STANDARD,
		NEARLINE, COLDLINE, ARCHIVE.

	.PARAMETER Policy
		Security policy identifier. 'ads' = Active Directory, 'public' = No Auth,
		'ldapds' = LDAP. Defaults to 'ads'.

	.PARAMETER KeyName
		The name of an encryption key. When CreateNewKey is $false, identifies the
		existing key to use. When CreateNewKey is $true, provides an optional name
		for the new key (defaults to the volume name if omitted).

	.PARAMETER CreateDefaultAccessPoint
		Whether to automatically create the default access point. Defaults to $true.

	.PARAMETER CaseSensitive
		Create the volume as case-sensitive.

	.PARAMETER Verify
		Polls the message endpoint until the operation is confirmed synced or
		failed. Without this switch, the function returns as soon as the NMC
		accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Increase for operations that may take longer.
		Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		re-fetches and returns the newly created volume object. Uses a 60-second
		timeout since volume creation can take longer than other operations.

	.PARAMETER NoTestForExisting
		Skips the pre-creation check for an existing volume, improving performance.

	.EXAMPLE
		New-NasuniVolume -NmcHostname nmc.example.com -UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Name 'NewVolume' -ProviderShortName 'amazons3' -PassThru

		Creates a new volume named 'NewVolume' on Amazon S3 and returns the
		volume object.

	.EXAMPLE
		New-NasuniVolume -NmcHostname nmc.example.com -UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Name 'Archive' -ProviderShortName 'azure' `
			-PermissionsPolicy 'NTFSONLY710' -Protocols 'CIFS' -Policy 'ads'

		Creates a CIFS volume named 'Archive' on Azure storage. Location
		defaults to 'US' because Azure location codes are functionally
		irrelevant - storage placement is determined by the credential.

	.EXAMPLE
		New-NasuniVolume -NmcHostname nmc.example.com -UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-Name 'MediaStore' -ProviderShortName 'googles3' `
			-Location 'US-EAST1' -StorageClass 'STANDARD' -PassThru

		Creates a Google Cloud Storage volume with STANDARD storage class.
		Both -Location and -StorageClass are required for Google volumes.

	.OUTPUTS
		PSCustomObject. The new volume object when -PassThru is specified.

	.NOTES
		Snake_case parameter aliases for pipeline and CSV import compatibility:
		filer_serial_number, permissions_policy, authenticated_access,
		create_new_key, cred_uuid, cred_name, provider_short_name,
		key_name, create_default_access_point, case_sensitive,
		storage_class.

	.LINK
		Import-NasuniVolume

	.LINK
		Get-NasuniFiler

	.LINK
		Get-NasuniCloudCredential
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[ValidateLength(1, 25)]
		[string]$Name,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet("MODEBITS60", "NTFS60", "NTFSMP", "NTFSONLY710", "POSIX60", "PUBLICMODE60")]
		[Alias('permissions_policy')]
		[string]$PermissionsPolicy,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('authenticated_access')]
		[bool]$AuthenticatedAccess = $true,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('create_new_key')]
		[switch]$CreateNewKey,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet("CIFS", "NFS", "FTP")]
		[string[]]$Protocols = "CIFS",

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('cred_uuid')]
		[string]$CredUuid,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('cred_name')]
		[string]$CredName,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[ValidateSet("amazons3", "azure", "cleversafe", "hcp", "ibmcos", "vipr", "googles3")]
		[Alias('provider_short_name')]
		[string]$ProviderShortName,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Location,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet("STANDARD", "NEARLINE", "COLDLINE", "ARCHIVE")]
		[Alias('storage_class')]
		[string]$StorageClass,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet("ads", "ldapds", "public")]
		[string]$Policy = "ads",

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('key_name')]
		[string]$KeyName,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('create_default_access_point')]
		[bool]$CreateDefaultAccessPoint = $true,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('case_sensitive')]
		[switch]$CaseSensitive,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru,

		[switch]$NoTestForExisting
	)

	begin {
		if (-not $UserName) {
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString -UserName $UserName
		}

		$KnownLocations = @{
			amazons3   = @(
				'us-east-1', 'us-east-2', 'us-west-1', 'us-west-2',
				'af-south-1', 'ap-east-1', 'ap-south-1',
				'ap-south-2', 'ap-southeast-1', 'ap-southeast-2',
				'ap-southeast-3', 'ap-southeast-4',
				'ap-northeast-1', 'ap-northeast-2',
				'ap-northeast-3', 'ca-central-1', 'ca-west-1',
				'eu-central-1', 'eu-central-2', 'eu-west-1',
				'eu-west-2', 'eu-west-3', 'eu-south-1',
				'eu-south-2', 'eu-north-1', 'il-central-1',
				'me-south-1', 'me-central-1', 'sa-east-1',
				'us-gov-east-1', 'us-gov-west-1'
			)
			azure      = @(
				'ASIA', 'AUSTRALIAEAST', 'AUSTRALIASOUTHEAST',
				'CANADACENTRAL', 'CANADAEAST', 'CUS', 'EJAPAN',
				'EU', 'EUS2', 'KOREACENTRAL', 'KOREASOUTH',
				'NCUS', 'SBRAZIL', 'SCUS', 'SEASIA', 'UKSOUTH',
				'UKWEST', 'US', 'WCUS', 'WESTUS', 'WESTUS2',
				'WEU', 'WJAPAN'
			)
			googles3   = @(
				'US', 'US-CENTRAL1', 'US-EAST1', 'US-EAST4',
				'US-EAST5', 'US-SOUTH1', 'US-WEST1', 'US-WEST2',
				'US-WEST3', 'US-WEST4',
				'NORTHAMERICA-NORTHEAST1',
				'NORTHAMERICA-NORTHEAST2',
				'SOUTHAMERICA-EAST1', 'SOUTHAMERICA-WEST1',
				'EUROPE-CENTRAL2', 'EUROPE-NORTH1',
				'EUROPE-SOUTHWEST1', 'EUROPE-WEST1',
				'EUROPE-WEST2', 'EUROPE-WEST3', 'EUROPE-WEST4',
				'EUROPE-WEST6', 'EUROPE-WEST8', 'EUROPE-WEST9',
				'EUROPE-WEST10', 'EUROPE-WEST12',
				'ASIA', 'ASIA-EAST1', 'ASIA-EAST2',
				'ASIA-NORTHEAST1', 'ASIA-NORTHEAST2',
				'ASIA-NORTHEAST3', 'ASIA-SOUTH1', 'ASIA-SOUTH2',
				'ASIA-SOUTHEAST1', 'ASIA-SOUTHEAST2',
				'AUSTRALIA-SOUTHEAST1', 'AUSTRALIA-SOUTHEAST2',
				'ME-CENTRAL1', 'ME-CENTRAL2', 'ME-WEST1',
				'AFRICA-SOUTH1'
			)
			vipr       = @('None')
			cleversafe = @('None')
			ibmcos     = @('None')
		}
	}

	process {
		if ($Protocols -eq "CIFS" -and
			($PermissionsPolicy -eq "" -or $null -eq $PermissionsPolicy)) {
			$PermissionsPolicy = "NTFSONLY710"
		}

		$NoCredUuid = $CredUuid -eq "" -or $null -eq $CredUuid
		$NoCredName = $CredName -eq "" -or $null -eq $CredName
		$NoKeyName  = $KeyName -eq "" -or $null -eq $KeyName

		if ($NoKeyName -and $NoCredUuid -and $NoCredName) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Create volume" `
				-Context @{ reason = "KeyName, CredUuid, or CredName is required" }
			Write-Error $ErrorMsg
			return
		}

		if (-not $CreateNewKey -and $NoKeyName) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Create volume" `
				-Context @{ reason = "KeyName is required when CreateNewKey is false" }
			Write-Error $ErrorMsg
			return
		}

		if ($ProviderShortName -eq 'azure' -and -not $Location) {
			$Location = 'US'
			Write-Verbose (
				"No -Location specified for Azure. Defaulting to 'US'. " +
				"Azure location codes are syntactically required by the " +
				"API but do not affect storage placement."
			)
		}

		$LocationRequiredProviders = @('amazons3', 'azure', 'googles3')
		if ($ProviderShortName -in $LocationRequiredProviders -and
			-not $Location) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Create volume" `
				-Context @{
					reason   = "Location is required for provider '$ProviderShortName'"
					provider = $ProviderShortName
				}
			Write-Error $ErrorMsg
			return
		}

		if ($ProviderShortName -in @('azure', 'googles3') -and $Location) {
			$Location = $Location.ToUpper()
		}

		if ($Location -and $ProviderShortName -ne 'hcp' -and
			$KnownLocations.ContainsKey($ProviderShortName)) {
			$ValidLocations = $KnownLocations[$ProviderShortName]
			if ($Location -notin $ValidLocations) {
				Write-Warning (
					"'$Location' is not a recognized location " +
					"for provider '$ProviderShortName'. The request " +
					"will still be sent, but may be rejected " +
					"by the API. Recognized locations may " +
					"vary by NMC version."
				)
			}
		}

		if ($ProviderShortName -eq 'googles3' -and -not $StorageClass) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Create volume" `
				-Context @{
					reason   = "StorageClass is required for provider 'googles3'"
					provider = $ProviderShortName
				}
			Write-Error $ErrorMsg
			return
		}

		if ($Policy -eq "ldapds" -and -not $AuthenticatedAccess) {
			$ErrorMsg = Format-ErrorMessage `
				-Action "Create volume" `
				-Context @{ reason = "Policy 'ldapds' requires AuthenticatedAccess to be true" }
			Write-Error $ErrorMsg
			return
		}

		if (-not $NoCredName) {
			$ShortToDisplay = @{
				'amazons3'   = 'Amazon S3'
				'azure'      = 'Microsoft Azure'
				'cleversafe' = 'Cleversafe'
				'hcp'        = 'Hitachi Content Platform'
				'ibmcos'     = 'IBM Cloud Object Storage'
				'vipr'       = 'Dell EMC ECS'
				'googles3'   = 'Google Cloud Storage'
			}
			$ProviderDisplayName = $ShortToDisplay[$ProviderShortName]

			$AllCreds = @(Get-NasuniCloudCredential `
				-NmcHostname $NmcHostname `
				-UserName $UserName `
				-Password $Password `
				-Raw -Verbose:$false)

			$MatchingCreds = @($AllCreds | Where-Object {
				$_.name -eq $CredName -and
				$_.cloud_provider -eq $ProviderDisplayName
			})

			$UniqueUuids = @($MatchingCreds |
				ForEach-Object { $_.cred_uuid } |
				Select-Object -Unique)

			if ($UniqueUuids.Count -eq 0) {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Create volume" `
					-Context @{
						reason   = (
							"No credential named '$CredName' found " +
							"for provider '$ProviderShortName'"
						)
						provider = $ProviderShortName
					}
				Write-Error $ErrorMsg
				return
			}

			if ($UniqueUuids.Count -gt 1) {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Create volume" `
					-Context @{
						reason   = (
							"Multiple credentials named '$CredName' " +
							"found for provider '$ProviderShortName' " +
							"with different UUIDs. Use -CredUuid to " +
							"specify the exact credential."
						)
						provider = $ProviderShortName
					}
				Write-Error $ErrorMsg
				return
			}

			$ResolvedUuid = $UniqueUuids[0]

			if (-not $NoCredUuid -and $CredUuid -ne $ResolvedUuid) {
				$ErrorMsg = Format-ErrorMessage `
					-Action "Create volume" `
					-Context @{
						reason = (
							"Credential name '$CredName' resolves to " +
							"UUID '$ResolvedUuid', but -CredUuid was " +
							"specified as '$CredUuid'. These do not " +
							"match. Specify either -CredName or " +
							"-CredUuid alone, or correct the mismatch."
						)
					}
				Write-Error $ErrorMsg
				return
			}

			$CredUuid = $ResolvedUuid
			Write-Verbose (
				"Resolved credential name '$CredName' to " +
				"UUID '$CredUuid' for provider '$ProviderShortName'."
			)
		}

		try {
			if (-not $NoTestForExisting) {
				$Parameters = @{
					UserName    = $UserName
					Password    = $Password
					NmcHostname = $NmcHostname
				}

				Write-Verbose "Checking for an existing volume named '$Name'..."
				$ExistingVolume = Get-NasuniVolume @Parameters -Verbose:$false |
					Where-Object Name -eq $Name
				if ($ExistingVolume) {
					Write-Warning (
						"Creating a Volume ('$Name'):" +
						" Volume already exists."
					)
					if ($PassThru) {
						Write-Output $ExistingVolume
					}
					return
				}
			}

			$ProviderParameters = @{
				shortname = $ProviderShortName
			}

			if ($Location) {
				$ProviderParameters["location"] = $Location
			}

			if ($StorageClass) {
				$ProviderParameters["storage_class"] = $StorageClass
			}

			if ($CredUuid -ne "" -and $null -ne $CredUuid) {
				$ProviderParameters["cred_uuid"] = $CredUuid
			}

			$ProtocolParameters = @{
				protocols = $Protocols
			}

			switch ($Protocols) {
				"CIFS" {
					$ProtocolParameters["permissions_policy"] = $PermissionsPolicy
				}

				"NFS" {
					if ($PermissionsPolicy -eq "NTFSONLY710") {
						$ErrorMsg = Format-ErrorMessage `
							-Action "Create volume" `
							-Context @{
								reason = "Permissions policy '$PermissionsPolicy' is not compatible with protocol '$Protocols'"
							}
						Write-Error $ErrorMsg
						return
					}
				}

				"FTP" {
					if ($PermissionsPolicy -eq "NTFSONLY710") {
						$ErrorMsg = Format-ErrorMessage `
							-Action "Create volume" `
							-Context @{
								reason = "Permissions policy '$PermissionsPolicy' is not compatible with protocol '$Protocols'"
							}
						Write-Error $ErrorMsg
						return
					}
				}

				default {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Create volume" `
						-Context @{ reason = "Unhandled protocol '$Protocols'" }
					Write-Error $ErrorMsg
					return
				}
			}

			$PolicyLabelMap = @{
				ads    = "Active Directory"
				public = "Publicly Available"
				ldapds = "LDAP Directory Services"
			}

			$AuthParameters = @{
				authenticated_access = $AuthenticatedAccess
				policy               = $Policy
				policy_label         = $PolicyLabelMap[$Policy]
			}

			$OptionParameters = @{
				create_default_access_point = $CreateDefaultAccessPoint
			}

			if ($CreateNewKey) {
				$OptionParameters["create_new_key"] = $true
			}

			if ($KeyName -ne "" -and $null -ne $KeyName) {
				$OptionParameters["key_name"] = $KeyName
			}

			$BodyParameters = @{
				filer_serial_number = $FilerSerialNumber
				provider            = $ProviderParameters
				name                = $Name
				protocols           = $ProtocolParameters
				auth                = $AuthParameters
				options             = $OptionParameters
				case_sensitive      = [bool]$CaseSensitive
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/"

			if (-not $PSCmdlet.ShouldProcess(
				"volume $Name on NEA $FilerSerialNumber",
				"Create")) {
				return
			}

			$RestParams = @{
				Hostname     = $NmcHostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Post'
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
					Action           = "Volume '$Name' creation"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 18416
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.Volume')
						$FilerLookup = Get-FilerLookup -NmcHostname $NmcHostname -UserName $UserName -Password $Password
						$FilerInfo = $FilerLookup[$Resource.Filer_Serial_Number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						$GetParams = @{
							UserName    = $UserName
							Password    = $Password
							NmcHostname = $NmcHostname
							Verbose     = $false
						}
						$AppliedUrl =
							$SyncResult.links.applied_resource.href
						if ($AppliedUrl) {
							$GetParams['VolumeGuid'] =
								$AppliedUrl.TrimEnd('/').Split('/')[-1]
							$NewVolume = Get-NasuniVolume @GetParams
						} else {
							$NewVolume = Get-NasuniVolume @GetParams |
								Where-Object Name -EQ $Name
						}
						Write-Output $NewVolume
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): An error has occurred:" +
				" $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Create volume" `
				-Context @{vol = $Name; filer = $FilerSerialNumber} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
