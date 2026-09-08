function New-NasuniShare {
	<#
	.SYNOPSIS
		Creates a new SMB share on a Nasuni Edge Appliance via the NMC API.

	.DESCRIPTION
		Creates a new SMB share for a specified volume and Edge Appliance using the
		Nasuni Management Console (NMC) API. Supports pipeline input for bulk operations
		and the -PassThru switch to return the newly created share object. For bulk share
		create or update from CSV files, use Import-NasuniShare instead, which handles
		boolean string conversion automatically.

	.PARAMETER UserName
		NMC API username. Defaults to cached credentials via Get-Password. Required for
		unattended automation to enable password caching.

	.PARAMETER Password
		NMC API password. Prefer omitting this parameter and using -UserName with the
		password caching system, which secures passwords via DPAPI.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER VolumeGuid
		The GUID of the target Nasuni volume. Find via
		Get-NasuniVolume or NMC File Browser URL.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find via
		Get-NasuniFiler.

	.PARAMETER Name
		The name of the share (not a UNC path). Maximum 32 characters. Appending a $
		symbol does not hide the share from browsing; set Browseable to $false instead.

	.PARAMETER Path
		The full path from root to the folder to share. Start with a backslash and
		delimit with backslashes (e.g. '\' for root, '\Folder\Sub' for subfolders).
		Forward slashes are automatically converted to backslashes.

	.PARAMETER Comment
		An optional comment to associate with the share.

	.PARAMETER ReadOnly
		Prevent users from changing share contents.

	.PARAMETER Browseable
		Whether the share is visible when browsing. Defaults to $true.

	.PARAMETER HostsAllow
		IP addresses or IP/netmask values (space-separated) allowed to access the
		share. Blank allows all hosts.

	.PARAMETER HideUnreadable
		Whether to hide files and folders the user lacks access to (Access-Based
		Enumeration). Defaults to $true.

	.PARAMETER EnablePreviousVersions
		Enable Previous Versions support on the share.

	.PARAMETER CaseSensitive
		Treat file and folder names as case-sensitive.

	.PARAMETER EnableSnapshotDirs
		Allow clients to access hidden snapshot directories.

	.PARAMETER HomedirSupport
		Home directory support. 0 = Disable, 2 = Enable.

	.PARAMETER Mobile
		Enable Sync and Mobile Access for the share. Required for the Nasuni
		Data API.

	.PARAMETER BrowserAccess
		Enable Web Access for the share.

	.PARAMETER AioEnabled
		Enables Asynchronous I/O for concurrent read/write access per client connection.
		Defaults to $true.

	.PARAMETER VetoFiles
		Block file patterns. Specify file or directory name patterns that the share will
		make invisible and inaccessible. Use wildcard characters '*' and '?'. The '/'
		character is not valid. This feature can break compatibility with some clients.

	.PARAMETER FruitEnabled
		Enable enhanced support for Mac OS X.

	.PARAMETER SmbEncrypt
		Configures the SMB Encryption setting. Valid values: '', 'optional', 'desired',
		'required'. Defaults to '' (optional).

	.PARAMETER AglOplocks
		Oplocks for Advanced Global Locking. Only applies to 9.12+ NEAs using
		Advanced Global File Lock.

	.PARAMETER AuthAll
		When $true, all users can authenticate. Do not combine with ROUsers,
		ROGroups, RWUsers, or RWGroups. When any identity list is set and
		this parameter is omitted, the request sends authall false so the
		lists take effect. Blank list cells are omitted and do not imply
		authall false; only a converted list (including #CLEAR) does.

	.PARAMETER ROUsers
		Users to grant read-only access. Separate multiple entries with
		semicolons. Format: DOMAIN\sAMAccountName.

	.PARAMETER ROGroups
		Groups to grant read-only access.

	.PARAMETER RWUsers
		Users to grant read-write access.

	.PARAMETER RWGroups
		Groups to grant read-write access.

	.PARAMETER DenyUsers
		Users to deny access.

	.PARAMETER DenyGroups
		Groups to deny access.

	.PARAMETER SharedLinksEnabled
		Enable shared links for Web Access.

	.PARAMETER LinkForcePassword
		Require passwords on all shared links.

	.PARAMETER LinkAllowRw
		Allow creating shared links with write access.

	.PARAMETER ExternalShareUrl
		External hostname for shared links.

	.PARAMETER LinkExpireLimit
		Maximum number of days until shared links expire. Set to 0 for
		unlimited.

	.PARAMETER LinkAuthAll
		Allow all users to create shared links.

	.PARAMETER LinkAllowGroupsRo
		Groups allowed to create read-only links.

	.PARAMETER LinkAllowGroupsRw
		Groups allowed to create read-write links.

	.PARAMETER LinkDenyGroups
		Groups denied from creating links.

	.PARAMETER LinkAllowUsersRo
		Users allowed to create read-only links.

	.PARAMETER LinkAllowUsersRw
		Users allowed to create read-write links.

	.PARAMETER LinkDenyUsers
		Users denied from creating links.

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
		re-fetches and returns the newly created share object.

	.PARAMETER ValidatePath
		Checks whether the specified path exists on the volume before creating
		the share. If the path does not exist, a non-terminating error is raised.
		If the path exists but differs in case, you are prompted to confirm the
		correction. Use -Force to auto-accept case corrections.

	.PARAMETER Force
		Suppresses the confirmation prompt when -ValidatePath detects a case
		mismatch and automatically applies the corrected path.

	.PARAMETER NoTestForExisting
		Skips the pre-creation check for an existing share, improving performance.

	.EXAMPLE
		New-NasuniShare -NmcHostname nmc.example.com -UserName admin `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-Name 'Data' -Path '\Data'

		Creates a share named 'Data' pointing to the \Data folder.

	.EXAMPLE
		New-NasuniShare -NmcHostname nmc.example.com -UserName admin -PassThru `
			-FilerSerialNumber '1ec244ee-3d72-4fc0-9598-b213472d3b80' `
			-VolumeGuid '4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0' `
			-Name 'Root$' -Browseable $false -Path '\'

		Creates a hidden administrative share for the root folder and passes the
		share object down the pipeline.

	.OUTPUTS
		PSCustomObject. The new share object when -PassThru is specified.

	.NOTES
		Snake_case parameter aliases are provided for pipeline compatibility:
		volume_guid, filer_serial_number, hide_unreadable, enable_previous_vers,
		case_sensitive, enable_snapshot_dirs, homedir_support, browser_access,
		aio_enabled, veto_files, fruit_enabled, smb_encrypt, agl_oplocks,
		hosts_allow, ro_users, ro_groups, rw_users, rw_groups, deny_users,
		deny_groups, shared_links_enabled, link_force_password, link_allow_rw,
		external_share_url, link_expire_limit, link_auth_authall,
		link_auth_allow_groups_ro, link_auth_allow_groups_rw,
		link_auth_deny_groups, link_auth_allow_users_ro,
		link_auth_allow_users_rw, link_auth_deny_users.

	.LINK
		Import-NasuniShare

	.LINK
		Get-NasuniVolume

	.LINK
		Get-NasuniFiler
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
		[Alias('volume_guid', 'guid')]
		[string]$VolumeGuid,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[ValidateLength(1, 32)]
		[string]$Name,

		[Parameter(ValueFromPipelineByPropertyName = $true, Mandatory = $true)]
		[string]$Path,

		[string]$Comment,

		[switch]$ReadOnly,

		[bool]$Browseable = $true,

		[Alias('hosts_allow')]
		[string]$HostsAllow,

		[Alias('hide_unreadable')]
		[bool]$HideUnreadable = $true,

		[Alias('enable_previous_vers')]
		[switch]$EnablePreviousVersions,

		[Alias('case_sensitive')]
		[switch]$CaseSensitive,

		[Alias('enable_snapshot_dirs')]
		[switch]$EnableSnapshotDirs,

		[Alias('homedir_support')]
		[ValidateSet(0, 2)]
		[int]$HomedirSupport,

		[switch]$Mobile,

		[Alias('browser_access')]
		[switch]$BrowserAccess,

		[Alias('aio_enabled')]
		[bool]$AioEnabled = $true,

		[Alias('veto_files')]
		[string]$VetoFiles,

		[Alias('fruit_enabled')]
		[switch]$FruitEnabled,

		[Parameter()]
		[ValidateSet('', 'optional', 'desired', 'required')]
		[Alias('smb_encrypt')]
		[string]$SmbEncrypt = "",

		[Alias('agl_oplocks')]
		[switch]$AglOplocks,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$AuthAll,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('ro_users')]
		[string[]]$ROUsers,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('ro_groups')]
		[string[]]$ROGroups,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('rw_users')]
		[string[]]$RWUsers,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('rw_groups')]
		[string[]]$RWGroups,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('deny_users')]
		[string[]]$DenyUsers,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('deny_groups')]
		[string[]]$DenyGroups,

		[Alias('shared_links_enabled')]
		[switch]$SharedLinksEnabled,

		[Alias('link_force_password')]
		[switch]$LinkForcePassword,

		[Alias('link_allow_rw')]
		[switch]$LinkAllowRw,

		[Alias('external_share_url')]
		[string]$ExternalShareUrl,

		[Alias('link_expire_limit')]
		[int]$LinkExpireLimit,

		[Alias('link_auth_authall')]
		[switch]$LinkAuthAll,

		[Alias('link_auth_allow_groups_ro')]
		[string[]]$LinkAllowGroupsRo,

		[Alias('link_auth_allow_groups_rw')]
		[string[]]$LinkAllowGroupsRw,

		[Alias('link_auth_deny_groups')]
		[string[]]$LinkDenyGroups,

		[Alias('link_auth_allow_users_ro')]
		[string[]]$LinkAllowUsersRo,

		[Alias('link_auth_allow_users_rw')]
		[string[]]$LinkAllowUsersRw,

		[Alias('link_auth_deny_users')]
		[string[]]$LinkDenyUsers,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru,

		[switch]$ValidatePath,

		[switch]$Force,

		[switch]$NoTestForExisting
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
			if (-not $NoTestForExisting) {
				$Parameters = @{
					UserName          = $UserName
					Password          = $Password
					NmcHostname       = $NmcHostname
					VolumeGuid        = $VolumeGuid
					FilerSerialNumber = $FilerSerialNumber
				}

				$ExistingShare = Get-NasuniShare @Parameters |
					Where-Object Name -eq $Name
				if ($ExistingShare) {
					Write-Warning (
						"Creating a share ('$Name','$Path'):" +
						" Share already exists on NEA '$FilerSerialNumber'."
					)
					if ($PassThru) {
						Write-Output $ExistingShare
					}
					return
				}
			}

			if ($ValidatePath) {
				$TestResult = Test-VolumePath `
					-NmcHostname $NmcHostname `
					-UserName $UserName `
					-Password $Password `
					-VolumeGuid $VolumeGuid `
					-FilerSerialNumber $FilerSerialNumber `
					-Path $Path

				if ($TestResult.AccessError) {
					Write-Warning (
						"Path validation skipped for '$Path': " +
						$TestResult.AccessError
					)
				} elseif ($TestResult.CaseMismatch) {
					$CorrectedPath = $TestResult.CorrectPath
					if ($Force -or $PSCmdlet.ShouldContinue(
						"Correct path '$Path' to '$CorrectedPath'?",
						"Path case mismatch")) {
						Write-Verbose "Correcting path '$Path' to '$CorrectedPath'."
						$Path = $CorrectedPath
				} else {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Create share" `
						-Context @{
							path   = $Path
							reason = "Path case mismatch (actual: '$CorrectedPath')"
						}
					Write-Error $ErrorMsg
					return
				}
				} elseif (-not $TestResult.Exists) {
					$ErrorMsg = Format-ErrorMessage `
						-Action "Create share" `
						-Context @{
							path   = $Path
							vol    = $VolumeGuid
							reason = "Path does not exist on volume"
						}
					Write-Error $ErrorMsg
					return
				}
			}

			$Path = $Path -replace '/', '\'

			if ($SmbEncrypt -eq "optional") {
				$SmbEncrypt = ""
			}

			$BodyParameters = @{
				name                 = $Name
				path                 = $Path
				browseable           = $Browseable
				hide_unreadable      = $HideUnreadable
				enable_previous_vers = [bool]$EnablePreviousVersions
				aio_enabled          = $AioEnabled
				fruit_enabled        = [bool]$FruitEnabled
			}

			$OptionalFields = @{
				ReadOnly           = 'readonly'
				Comment            = 'comment'
				HostsAllow         = 'hosts_allow'
				CaseSensitive      = 'case_sensitive'
				EnableSnapshotDirs = 'enable_snapshot_dirs'
				HomedirSupport     = 'homedir_support'
				Mobile             = 'mobile'
				BrowserAccess      = 'browser_access'
				VetoFiles          = 'veto_files'
				AglOplocks         = 'agl_oplocks'
			}

			foreach ($Param in $OptionalFields.GetEnumerator()) {
				if ($PSBoundParameters.ContainsKey($Param.Key)) {
					$Val = $PSBoundParameters[$Param.Key]
					if ($Val -is [System.Management.Automation.SwitchParameter]) {
						$Val = $Val.IsPresent
					} elseif (Test-ClearSentinel $Val) {
						$Val = ''
					}
					$BodyParameters[$Param.Value] = $Val
				}
			}

			if ($SmbEncrypt) {
				$BodyParameters["smb_encrypt"] = $SmbEncrypt
			}

			$AuthParamNames = @(
				'AuthAll', 'ROUsers', 'ROGroups',
				'RWUsers', 'RWGroups', 'DenyUsers', 'DenyGroups'
			)
			$HasAuth = $false
			foreach ($AuthParam in $AuthParamNames) {
				if ($PSBoundParameters.ContainsKey($AuthParam)) {
					$HasAuth = $true
					break
				}
			}

			if ($HasAuth) {
				$Auth = @{}

				if ($PSBoundParameters.ContainsKey('AuthAll') -and
					-not [string]::IsNullOrWhiteSpace($AuthAll)) {
					if (Test-ClearSentinel $AuthAll) {
						throw "Cannot use #CLEAR on AuthAll."
					}
					$AuthAllBoolean = Convert-StringToBoolean `
						$AuthAll -ReturnNullOnFailure
					if ($null -eq $AuthAllBoolean) {
						throw "Invalid AuthAll value '$AuthAll'."
					}
					$Auth['authall'] = if ($AuthAllBoolean) {
						"true"
					} else {
						"false"
					}
				}

				# NMC defaults authall to true. List-only auth on create
				# without an explicit authall value leaves authall true,
				# and the NMC then ignores identity lists. When any
				# converted list is present and AuthAll was omitted,
				# send false so the lists take effect. Blank bound cells
				# are omitted and do not count as a list.
				$Lists = @{}
				if ($PSBoundParameters.ContainsKey('ROUsers')) {
					$Lists['ro_users'] = $ROUsers
				}
				if ($PSBoundParameters.ContainsKey('ROGroups')) {
					$Lists['ro_groups'] = $ROGroups
				}
				if ($PSBoundParameters.ContainsKey('RWUsers')) {
					$Lists['rw_users'] = $RWUsers
				}
				if ($PSBoundParameters.ContainsKey('RWGroups')) {
					$Lists['rw_groups'] = $RWGroups
				}
				if ($PSBoundParameters.ContainsKey('DenyUsers')) {
					$Lists['deny_users'] = $DenyUsers
				}
				if ($PSBoundParameters.ContainsKey('DenyGroups')) {
					$Lists['deny_groups'] = $DenyGroups
				}
				$HasListAuth = Add-ShareAuthLists `
					-Auth $Auth -Lists $Lists
				if ($HasListAuth -and -not $Auth.ContainsKey('authall')) {
					$Auth['authall'] = 'false'
				}

				if ($Auth.Count -gt 0) {
					$BodyParameters['auth'] = $Auth
				}
			}

			$WebAccessFields = @{
				SharedLinksEnabled = 'shared_links_enabled'
				LinkForcePassword  = 'link_force_password'
				LinkAllowRw        = 'link_allow_rw'
				ExternalShareUrl   = 'external_share_url'
				LinkExpireLimit    = 'link_expire_limit'
			}

			foreach ($Param in $WebAccessFields.GetEnumerator()) {
				if ($PSBoundParameters.ContainsKey($Param.Key)) {
					$Val = $PSBoundParameters[$Param.Key]
					if ($Val -is [System.Management.Automation.SwitchParameter]) {
						$Val = $Val.IsPresent
					} elseif (Test-ClearSentinel $Val) {
						$Val = ''
					}
					$BodyParameters[$Param.Value] = $Val
				}
			}

			$LinkAuthParamNames = @(
				'LinkAuthAll', 'LinkAllowGroupsRo', 'LinkAllowGroupsRw',
				'LinkDenyGroups', 'LinkAllowUsersRo', 'LinkAllowUsersRw',
				'LinkDenyUsers'
			)
			$HasLinkAuth = $false
			foreach ($LinkParam in $LinkAuthParamNames) {
				if ($PSBoundParameters.ContainsKey($LinkParam)) {
					$HasLinkAuth = $true
					break
				}
			}

			if ($HasLinkAuth) {
				$LinkAuth = @{}

				if ($PSBoundParameters.ContainsKey('LinkAuthAll')) {
					$LinkAuth['authall'] = [bool]$LinkAuthAll
				}
				if ($PSBoundParameters.ContainsKey('LinkAllowGroupsRo')) {
					$SplitList = ConvertFrom-DelimitedList $LinkAllowGroupsRo
					if ($null -ne $SplitList) {
						$LinkAuth['allow_groups_ro'] = $SplitList
					}
				}
				if ($PSBoundParameters.ContainsKey('LinkAllowGroupsRw')) {
					$SplitList = ConvertFrom-DelimitedList $LinkAllowGroupsRw
					if ($null -ne $SplitList) {
						$LinkAuth['allow_groups_rw'] = $SplitList
					}
				}
				if ($PSBoundParameters.ContainsKey('LinkDenyGroups')) {
					$SplitList = ConvertFrom-DelimitedList $LinkDenyGroups
					if ($null -ne $SplitList) {
						$LinkAuth['deny_groups'] = $SplitList
					}
				}
				if ($PSBoundParameters.ContainsKey('LinkAllowUsersRo')) {
					$SplitList = ConvertFrom-DelimitedList $LinkAllowUsersRo
					if ($null -ne $SplitList) {
						$LinkAuth['allow_users_ro'] = $SplitList
					}
				}
				if ($PSBoundParameters.ContainsKey('LinkAllowUsersRw')) {
					$SplitList = ConvertFrom-DelimitedList $LinkAllowUsersRw
					if ($null -ne $SplitList) {
						$LinkAuth['allow_users_rw'] = $SplitList
					}
				}
				if ($PSBoundParameters.ContainsKey('LinkDenyUsers')) {
					$SplitList = ConvertFrom-DelimitedList $LinkDenyUsers
					if ($null -ne $SplitList) {
						$LinkAuth['deny_users'] = $SplitList
					}
				}

				if ($LinkAuth.Count -gt 0) {
					$BodyParameters['link_auth'] = $LinkAuth
				}
			}

			$Body = ConvertTo-Json -InputObject $BodyParameters -Depth 4

			$Uri = "https://$NmcHostname/api/$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/shares/"

			if (-not $PSCmdlet.ShouldProcess(
				"share $Name at $Path on NEA $FilerSerialNumber",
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
					Action           = "Share '$Name' creation"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 4713
					MaxBaseIntervalMs = 2000
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.Share')
						$FilerLookup = Get-FilerLookup -NmcHostname $NmcHostname -UserName $UserName -Password $Password
						$FilerInfo = $FilerLookup[$Resource.Filer_Serial_Number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							NmcHostname       = $NmcHostname
							VolumeGuid        = $VolumeGuid
							FilerSerialNumber = $FilerSerialNumber
						}
						$AppliedUrl =
							$SyncResult.links.applied_resource.href
						$ParsedId = 0
						if ($AppliedUrl -and
							[int]::TryParse(
								$AppliedUrl.TrimEnd('/').Split('/')[-1],
								[ref]$ParsedId)) {
							$GetParams['Id'] = $ParsedId
							$NewShare = Get-NasuniShare @GetParams
						} else {
							$NewShare = Get-NasuniShare @GetParams |
								Where-Object Name -EQ $Name
						}
						Write-Output $NewShare
					}
				}
			}
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): An error has occurred:" +
				" $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Create share" `
				-Context @{share = $Name; path = $Path} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
