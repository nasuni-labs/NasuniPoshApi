function Set-NasuniShare {
	<#
	.SYNOPSIS
		Updates properties of an existing Nasuni SMB share via
		the NMC API.

	.DESCRIPTION
		Sends a PATCH request to update any combination of share
		settings including name, path, browsing, encryption,
		authentication, permissions, and access options. Only
		parameters that are explicitly supplied are included in
		the request body.

		Pipe share objects from Get-NasuniShare to populate the
		VolumeGuid, FilerSerialNumber, and Id parameters
		automatically. Use -PassThru to return the updated share
		object for further pipeline processing.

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

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance.

	.PARAMETER Id
		The numeric ID of the target share. Obtain from
		Get-NasuniShare; not visible in the NMC UI.

	.PARAMETER Name
		New name for the share. Maximum 32 characters.

	.PARAMETER Path
		New path for the share. Backslashes are accepted.

	.PARAMETER Comment
		Comment to associate with the share.

	.PARAMETER ReadOnly
		When $true, users cannot change share contents.

	.PARAMETER Browseable
		Whether the share is visible when browsing.

	.PARAMETER HostsAllow
		IP addresses or IP/netmask values (space-separated)
		allowed to access the share. Blank allows all.

	.PARAMETER HideUnreadable
		Hide files/folders the user cannot access
		(Access-Based Enumeration).

	.PARAMETER EnablePreviousVersions
		Allow Previous Versions tab in Windows.

	.PARAMETER CaseSensitive
		Treat file/folder names as case-sensitive.

	.PARAMETER EnableSnapshotDirs
		Allow clients to access hidden snapshot directories.

	.PARAMETER HomedirSupport
		Home directory support. 0 = Disable, 2 = Enable.

	.PARAMETER Mobile
		Enable desktop and/or mobile device support.

	.PARAMETER BrowserAccess
		Enable web access for the share.

	.PARAMETER AioEnabled
		Asynchronous I/O for concurrent read/write per client.

	.PARAMETER VetoFiles
		Block file patterns. Wildcard characters '*' and '?'
		are supported.

	.PARAMETER FruitEnabled
		Enhanced Mac OS X support via SMB2 protocol.

	.PARAMETER SmbEncrypt
		SMB encryption: '' (optional), 'desired', or 'required'.

	.PARAMETER AglOplocks
		Oplocks for Advanced Global Locking (9.12+ NEAs).

	.PARAMETER AuthAll
		When $true, all users can authenticate. Do not combine
		with ROUsers, ROGroups, RWUsers, or RWGroups. When any
		identity list is set and this parameter is omitted, the
		request sends authall false so the lists take effect.
		Blank list cells are omitted and do not imply authall
		false; only a converted list (including #CLEAR) does.

	.PARAMETER ROUsers
		Users to grant read-only access.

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
		Polls the message endpoint until the operation is confirmed synced
		or failed. Without this switch, the function returns as soon as the
		NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Maximum seconds to wait for the NMC to confirm the operation.
		Default is 600. Ignored when -Verify is not specified.

	.PARAMETER PassThru
		Polls the NMC message endpoint to confirm the operation completed, then
		re-fetches and returns the updated share object.

	.EXAMPLE
		Get-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 |
			Where-Object Name -EQ "Data" |
			Set-NasuniShare -NmcHostname nmc.example.com `
				-UserName admin -Browseable $false

		Hides the "Data" share from browsing.

	.EXAMPLE
		Set-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 `
			-FilerSerialNumber 1ec244ee-3d72-4fc0-9598-b213472d3b80 `
			-Id 42 -SmbEncrypt 'required' -PassThru

		Requires SMB encryption on share ID 42 and returns the
		updated share object.

	.EXAMPLE
		Get-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin | Where-Object Name -EQ "Root$" |
			Set-NasuniShare -NmcHostname nmc.example.com `
				-UserName admin `
				-RWGroups "DOMAIN\Administrators" `
				-ROGroups "DOMAIN\Users"

		Sets read-write access for Administrators and read-only
		access for Users on the "Root$" share.

	.OUTPUTS
		PSCustomObject
		The updated share object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case aliases are provided for pipeline compatibility:
		volume_guid, filer_serial_number, hide_unreadable,
		enable_previous_vers, case_sensitive, enable_snapshot_dirs,
		homedir_support, browser_access, aio_enabled, veto_files,
		fruit_enabled, smb_encrypt, agl_oplocks, ro_users,
		ro_groups, rw_users, rw_groups, deny_users, deny_groups,
		hosts_allow, shared_links_enabled, link_force_password,
		link_allow_rw, external_share_url, link_expire_limit,
		link_auth_authall, link_auth_allow_groups_ro,
		link_auth_allow_groups_rw, link_auth_deny_groups,
		link_auth_allow_users_ro, link_auth_allow_users_rw,
		link_auth_deny_users.

	.LINK
		Get-NasuniShare

	.LINK
		New-NasuniShare

	.LINK
		Remove-NasuniShare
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
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(ValueFromPipelineByPropertyName = $true,
			Mandatory = $true)]
		[int]$Id,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateLength(1, 32)]
		[string]$Name,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Path,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Comment,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$ReadOnly,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$Browseable,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('hosts_allow')]
		[string]$HostsAllow,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('hide_unreadable')]
		[bool]$HideUnreadable,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('enable_previous_vers')]
		[bool]$EnablePreviousVersions,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('case_sensitive')]
		[bool]$CaseSensitive,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('enable_snapshot_dirs')]
		[bool]$EnableSnapshotDirs,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('homedir_support')]
		[ValidateSet(0, 2)]
		[int]$HomedirSupport,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[bool]$Mobile,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('browser_access')]
		[bool]$BrowserAccess,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('aio_enabled')]
		[bool]$AioEnabled,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('veto_files')]
		[string]$VetoFiles,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('fruit_enabled')]
		[bool]$FruitEnabled,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[ValidateSet('', 'desired', 'required')]
		[Alias('smb_encrypt')]
		[string]$SmbEncrypt,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('agl_oplocks')]
		[bool]$AglOplocks,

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

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('shared_links_enabled')]
		[bool]$SharedLinksEnabled,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_force_password')]
		[bool]$LinkForcePassword,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_allow_rw')]
		[bool]$LinkAllowRw,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('external_share_url')]
		[string]$ExternalShareUrl,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_expire_limit')]
		[int]$LinkExpireLimit,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_authall')]
		[bool]$LinkAuthAll,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_allow_groups_ro')]
		[string[]]$LinkAllowGroupsRo,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_allow_groups_rw')]
		[string[]]$LinkAllowGroupsRw,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_deny_groups')]
		[string[]]$LinkDenyGroups,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_allow_users_ro')]
		[string[]]$LinkAllowUsersRo,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_allow_users_rw')]
		[string[]]$LinkAllowUsersRw,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('link_auth_deny_users')]
		[string[]]$LinkDenyUsers,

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

			# Simple scalar fields
			$FieldMap = @{
				Name                   = 'name'
				Path                   = 'path'
				Comment                = 'comment'
				ReadOnly               = 'readonly'
				Browseable             = 'browseable'
				HostsAllow             = 'hosts_allow'
				HideUnreadable         = 'hide_unreadable'
				EnablePreviousVersions = 'enable_previous_vers'
				CaseSensitive          = 'case_sensitive'
				EnableSnapshotDirs     = 'enable_snapshot_dirs'
				HomedirSupport         = 'homedir_support'
				Mobile                 = 'mobile'
				BrowserAccess          = 'browser_access'
				AioEnabled             = 'aio_enabled'
				VetoFiles              = 'veto_files'
				FruitEnabled           = 'fruit_enabled'
				SmbEncrypt             = 'smb_encrypt'
				AglOplocks             = 'agl_oplocks'
				SharedLinksEnabled     = 'shared_links_enabled'
				LinkForcePassword      = 'link_force_password'
				LinkAllowRw            = 'link_allow_rw'
				ExternalShareUrl       = 'external_share_url'
				LinkExpireLimit        = 'link_expire_limit'
			}

			foreach ($Param in $FieldMap.GetEnumerator()) {
				if ($PSBoundParameters.ContainsKey($Param.Key)) {
					$Val = $PSBoundParameters[$Param.Key]
					if (Test-ClearSentinel $Val) {
						$Val = ''
					}
					$BodyParameters[$Param.Value] = $Val
				}
			}

			# Auth sub-object: only build when at least one auth param is supplied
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

				# NMC defaults authall to true. List-only auth patches
				# without an explicit authall value leave authall true,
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
					$LinkAuth['authall'] = $LinkAuthAll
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

			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/volumes/" +
				"$VolumeGuid/filers/$FilerSerialNumber/shares/$Id/"

			if (-not $PSCmdlet.ShouldProcess(
				"share $Id on volume $VolumeGuid",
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
					Action           = "Share '$Id' update"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					ResourceUri      = $Uri
					InitialDelayMs   = 2828
					MaxBaseIntervalMs = 2000
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams

				if ($PassThru -and $SyncResult) {
					if ($SyncResult.resource) {
						$Resource = $SyncResult.resource
						$Resource.PSObject.TypeNames.Insert(0, 'Nasuni.Share')
						$FilerLookup = Get-FilerLookup `
							-NmcHostname $NmcHostname `
							-UserName $UserName `
							-Password $Password
						$FilerInfo = $FilerLookup[$Resource.filer_serial_number]
						$Resource | Add-Member -NotePropertyName filer_description `
							-NotePropertyValue $FilerInfo.description
						Write-Output $Resource
					} else {
						$GetParams = @{
							UserName          = $UserName
							Password          = $Password
							VolumeGuid        = $VolumeGuid
							NmcHostname       = $NmcHostname
							FilerSerialNumber = $FilerSerialNumber
							Id                = $Id
						}
						$Share = Get-NasuniShare @GetParams
						Write-Output $Share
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
				-Action "Set share" `
				-Context @{ id = $Id } `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
