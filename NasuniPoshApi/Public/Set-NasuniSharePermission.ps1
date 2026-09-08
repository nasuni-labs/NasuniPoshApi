function Set-NasuniSharePermission {
	<#
	.SYNOPSIS
		Sets read-only and read-write user and group permissions
		on an existing Nasuni SMB share.

	.DESCRIPTION
		Convenience wrapper around Set-NasuniShare that focuses
		on authentication and permission settings for an existing
		Nasuni SMB share. You can grant read-only or read-write
		access to specific users and groups, or set the share to
		Authenticate All mode.

		For full share property updates (name, path, browsing,
		encryption, etc.), use Set-NasuniShare directly.

		Pipe share objects from Get-NasuniShare to populate the
		VolumeGuid, FilerSerialNumber, and Id parameters
		automatically. Import-Csv rows with those columns also
		pipe in. Semicolon-separated identity lists split into
		arrays. Blank list cells are omitted and do not imply
		authall false. Omitting AuthAll when a converted list is
		present causes Set-NasuniShare to send authall false.
		Use -PassThru to return the updated share object.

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
		The GUID of the target Nasuni volume. Find via
		Get-NasuniVolume or NMC File Browser URL.

	.PARAMETER FilerSerialNumber
		Serial number of the target Nasuni Edge Appliance. Find
		via Get-NasuniFiler.

	.PARAMETER Id
		The numeric ID of the target share. Obtain from
		Get-NasuniShare; not visible in the NMC UI.

	.PARAMETER AuthAll
		When set to $true, the share is configured for
		Authenticate All access. Do not combine with ROUsers,
		ROGroups, RWUsers, or RWGroups. Accepts string Boolean
		input ("TRUE"/"FALSE") for pipeline compatibility.
		Omitted or blank values are not sent. When any identity
		list is set and AuthAll is omitted, Set-NasuniShare sends
		authall false so the lists take effect. Blank list cells
		are omitted and do not imply authall false; only a
		converted list (including #CLEAR) does.

	.PARAMETER ROUsers
		One or more users to grant read-only access
		(e.g. "DOMAIN\User1").

	.PARAMETER ROGroups
		One or more groups to grant read-only access
		(e.g. "DOMAIN\Users").

	.PARAMETER RWUsers
		One or more users to grant read-write access
		(e.g. "DOMAIN\Admin1").

	.PARAMETER RWGroups
		One or more groups to grant read-write access
		(e.g. "DOMAIN\Administrators").

	.PARAMETER DenyUsers
		One or more users to deny access (e.g. "DOMAIN\User1").
		Accepts a semicolon-delimited string from CSV.

	.PARAMETER DenyGroups
		One or more groups to deny access (e.g. "DOMAIN\Users").
		Accepts a semicolon-delimited string from CSV.

	.PARAMETER AioEnabled
		Enables Asynchronous I/O for concurrent read/write access
		per client connection. Only included in the request body
		when explicitly specified.

	.PARAMETER AglOplocks
		Enables Oplocks for Advanced Global Locking. Supports
		client read caching and can accelerate some applications.
		Only applies to 9.12+ NEAs. Only included in the
		request body when explicitly specified.

	.PARAMETER VetoFiles
		Block file patterns. Specify file or directory name
		patterns that the share will make invisible and
		inaccessible. Use wildcard characters '*' and '?'. Only
		included in the request body when explicitly specified.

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
			Where-Object Name -EQ "Root$" |
			Set-NasuniSharePermission `
				-NmcHostname nmc.example.com `
				-UserName admin `
				-ROGroups "DOMAIN\Users" `
				-RWGroups "DOMAIN\Administrators",
					"DOMAIN\Executives"

		Set read-only permissions to "DOMAIN\Users" and
		read-write permissions to "DOMAIN\Administrators" and
		"DOMAIN\Executives" on the "Root$" share.

	.EXAMPLE
		Get-NasuniShare -NmcHostname nmc.example.com `
			-UserName admin `
			-VolumeGuid 4ead6f6a-08a9-44cb-a717-f99e9bdaa630_0 |
			Where-Object Name -EQ "Root$" |
			Set-NasuniSharePermission `
				-NmcHostname nmc.example.com `
				-UserName admin -AuthAll 'true'

		Set the "Root$" share to Authenticate All mode.

	.OUTPUTS
		PSCustomObject
		The updated share object when -PassThru is specified;
		otherwise no output.

	.NOTES
		Snake_case aliases (volume_guid, filer_serial_number, ro_users, ro_groups, rw_users, rw_groups) match API property names for pipeline binding.

	.LINK
		Set-NasuniShare

	.LINK
		Get-NasuniShare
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
		[int]$Id,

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
		[Alias('aio_enabled')]
		[bool]$AioEnabled,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('agl_oplocks')]
		[bool]$AglOplocks,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('veto_files')]
		[string]$VetoFiles,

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
		$Params = @{
			UserName          = $UserName
			Password          = $Password
			NmcHostname       = $NmcHostname
			VolumeGuid        = $VolumeGuid
			FilerSerialNumber = $FilerSerialNumber
			Id                = $Id
			Verify                = $Verify
			VerifyTimeoutSeconds  = $VerifyTimeoutSeconds
			PassThru              = $PassThru
		}

		$ForwardParams = @(
			'AuthAll', 'ROUsers', 'ROGroups',
			'RWUsers', 'RWGroups', 'DenyUsers', 'DenyGroups',
			'AioEnabled', 'AglOplocks', 'VetoFiles'
		)

		$listNames = @{
			ROUsers    = $true
			ROGroups   = $true
			RWUsers    = $true
			RWGroups   = $true
			DenyUsers  = $true
			DenyGroups = $true
		}

		foreach ($Name in $ForwardParams) {
			if (-not $PSBoundParameters.ContainsKey($Name)) {
				continue
			}
			$Value = $PSBoundParameters[$Name]
			if ($listNames.ContainsKey($Name)) {
				$Converted = ConvertFrom-DelimitedList $Value
				if ($null -eq $Converted) {
					continue
				}
				$Params[$Name] = $Converted
				continue
			}
			if ($Name -eq 'AuthAll') {
				if ([string]::IsNullOrWhiteSpace([string]$Value)) {
					continue
				}
				if (Test-ClearSentinel $Value) {
					throw "Cannot use #CLEAR on AuthAll."
				}
			}
			$Params[$Name] = $Value
		}

		if (-not $PSCmdlet.ShouldProcess(
			"share $Id on volume $VolumeGuid",
			"Set permissions")) {
			return
		}

		Set-NasuniShare @Params
	}
}
