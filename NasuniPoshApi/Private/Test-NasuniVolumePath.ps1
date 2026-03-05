function Test-NasuniVolumePath {
	<#
	.SYNOPSIS
		Tests whether a folder path exists on a Nasuni volume.

	.DESCRIPTION
		Uses Get-VolumeAccessMethod to determine the best access
		method (DataAPI or CIFS), then lists the parent directory
		to check whether the target folder exists. Differentiates
		between a path that does not exist and one that exists with
		different case.

	.PARAMETER NmcHostname
		The NMC hostname (DNS name or IP address).

	.PARAMETER UserName
		NMC API username.

	.PARAMETER Password
		NMC API password.

	.PARAMETER VolumeGuid
		GUID of the volume containing the path.

	.PARAMETER FilerSerialNumber
		Serial number of the Edge Appliance hosting the volume.

	.PARAMETER Path
		The folder path to validate (e.g., '\Projects\2024').

	.OUTPUTS
		PSCustomObject with Exists, CaseMismatch, CorrectPath,
		and AccessError properties.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[string]$UserName,

		[Parameter(Mandatory = $true)]
		[string]$Password,

		[Parameter(Mandatory = $true)]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true)]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true)]
		[string]$Path
	)

	$ResultTemplate = [PSCustomObject]@{
		Exists       = $false
		CaseMismatch = $false
		CorrectPath  = $null
		AccessError  = $null
	}

	$Normalized = $Path -replace '\\', '/'
	$Normalized = $Normalized.TrimStart('/')
	$Normalized = $Normalized.TrimEnd('/')

	if ($Normalized -eq '' -or $Path -eq '\' -or $Path -eq '/') {
		$ResultTemplate.Exists = $true
		return $ResultTemplate
	}

	$Parts = $Normalized -split '/'
	$LeafName = $Parts[-1]

	if ($Parts.Count -gt 1) {
		$ParentPath = ($Parts[0..($Parts.Count - 2)] -join '/')
	} else {
		$ParentPath = '/'
	}

	$AccessMethod = Get-VolumeAccessMethod `
		-NmcHostname $NmcHostname `
		-UserName $UserName `
		-Password $Password `
		-VolumeGuid $VolumeGuid `
		-FilerSerialNumber $FilerSerialNumber

	if (-not $AccessMethod.Available) {
		$ResultTemplate.AccessError = (
			"Cannot validate path: no reachable interface " +
			"or usable share on volume '$VolumeGuid' for " +
			"NEA '$FilerSerialNumber'."
		)
		return $ResultTemplate
	}

	$FolderNames = $null

	try {
		if ($AccessMethod.ScanMode -eq "DataAPI") {
			$ListParams = @{
				Hostname    = $AccessMethod.HostIP
				ShareName   = $AccessMethod.ShareName
				Path        = $ParentPath
				UserName    = $UserName
				Password    = $Password
				ErrorAction = 'Stop'
			}
			$Response = Get-NasuniDataApiFolderContents @ListParams

			$FolderNames = @(
				$Response.items |
					Where-Object { $_.type -eq 'directory' } |
					Select-Object -ExpandProperty name
			)
		} else {
			$UncPath = "\\$($AccessMethod.HostIP)\$($AccessMethod.ShareName)"
			if ($ParentPath -ne '/') {
				$UncParent = $ParentPath -replace '/', '\'
				$UncPath = "$UncPath\$UncParent"
			}

			if (-not (Test-Path -LiteralPath $UncPath)) {
				return $ResultTemplate
			}

			$FolderNames = @(
				Get-ChildItem -LiteralPath $UncPath -Directory -Force |
					Select-Object -ExpandProperty Name
			)
		}
	} catch {
		$ResultTemplate.AccessError = (
			"Error listing parent directory '$ParentPath': " +
			$_.Exception.Message
		)
		return $ResultTemplate
	}

	$ExactMatch = $FolderNames | Where-Object { $_ -ceq $LeafName }
	if ($ExactMatch) {
		$ResultTemplate.Exists = $true
		return $ResultTemplate
	}

	$CaseMatch = $FolderNames | Where-Object {
		$_.ToLower() -eq $LeafName.ToLower()
	}
	if ($CaseMatch) {
		$ActualLeaf = @($CaseMatch)[0]
		if ($Parts.Count -gt 1) {
			$CorrectFull = '\' + (
				($Parts[0..($Parts.Count - 2)] + $ActualLeaf) -join '\'
			)
		} else {
			$CorrectFull = "\$ActualLeaf"
		}

		$ResultTemplate.CaseMismatch = $true
		$ResultTemplate.CorrectPath = $CorrectFull
		return $ResultTemplate
	}

	return $ResultTemplate
}
