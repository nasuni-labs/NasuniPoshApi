function Get-SubfolderReport {
	<#
	.SYNOPSIS
		Scans volume subfolders and generates NasuniSubFolderReport objects.

	.DESCRIPTION
		Internal helper for Get-NasuniVolumeReport. Selects the best Nasuni Edge Appliance (NEA)
		and network interface, discovers subfolders via DataAPI or CIFS,
		and queries path size information for each subfolder.

		NEA selection: highest snapshot version NEA, falling back to
		the first NEA in the volume-NEA list. Share selection
		prioritizes mobile (DataAPI) > hide_unreadable=false+authall >
		hide_unreadable=false.

	.PARAMETER VolumeName
		Display name of the volume being scanned.

	.PARAMETER VolumeGuid
		GUID of the volume (used for share lookups).

	.PARAMETER VolumeFilerGuid
		GUID from the volume-NEA connection (passed to
		Get-NasuniPathInfo as Volume_Guid).

	.PARAMETER FilerSerial
		Serial number of the target NEA to scan.

	.PARAMETER FilerLookup
		Hashtable mapping NEA serial numbers to NEA objects.

	.PARAMETER NmcHostname
		DNS name or IP of the Nasuni Management Console.

	.PARAMETER UserName
		NMC API username.

	.PARAMETER Password
		NMC API password.

	.PARAMETER FolderDepth
		Subfolder scan depth (must be > 0).

	.PARAMETER ExcludeFolder
		Folder patterns to exclude from scanning.

	.PARAMETER IncludeFolder
		Folder patterns to include in scanning. Default: "*".

	.PARAMETER IncludeShare
		Share name patterns to include for scan access selection.
		Default: "*".

	.PARAMETER ExcludeShare
		Share name patterns to exclude from scan access selection.

	.PARAMETER NoRetry
		Disables retry logic for CIFS network errors.

	.PARAMETER MaxRetries
		Maximum retry attempts for CIFS network errors.

	.PARAMETER RetryDelay
		Initial retry delay in milliseconds (doubles each attempt).

	.OUTPUTS
		PSCustomObject (PSTypeName: NasuniSubFolderReport) per subfolder
		with Volume Name, Path, TB, Size, Bytes, Volume Guid, ScanMode,
		and Error properties.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$VolumeName,

		[Parameter(Mandatory = $true)]
		[string]$VolumeGuid,

		[Parameter(Mandatory = $true)]
		[string]$VolumeFilerGuid,

		[Parameter(Mandatory = $true)]
		[string]$FilerSerial,

		[Parameter(Mandatory = $true)]
		[hashtable]$FilerLookup,

		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true)]
		[string]$UserName,

		[string]$Password,

		[Parameter(Mandatory = $true)]
		[int]$FolderDepth,

		[string[]]$ExcludeFolder = ".nasuni",

		[string[]]$IncludeFolder = "*",

		[string[]]$IncludeShare = "*",

		[string[]]$ExcludeShare,

		[switch]$NoRetry,

		[int]$MaxRetries = 4,

		[int]$RetryDelay = 1000
	)

	# .nasuni is a Nasuni internal metadata directory that must always be
	# excluded -- NEAs block SMB enumeration of it, causing errors during
	# CIFS depth walks. Ensure it is present even when the caller overrides
	# the ExcludeFolder default with their own list.
	if ($ExcludeFolder -notcontains ".nasuni") {
		Write-Warning (
			"The '.nasuni' folder was not in the ExcludeFolder list. " +
			"It has been added automatically to prevent scan errors."
		)
		$ExcludeFolder = @(".nasuni") + $ExcludeFolder
	}

	# --- Regex and exclusion setup (lazy-initialized at script scope) ---

	if ($null -eq $script:RegexBackslash) {
		$RegexOpts = [System.Text.RegularExpressions.RegexOptions]'IgnoreCase, Compiled'
		$script:RegexBackslash = New-Object System.Text.RegularExpressions.Regex `
			-ArgumentList '\\', $RegexOpts
		# Collapse consecutive slashes (e.g. // -> /) so that absolute
		# patterns like /archive cannot accidentally match at interior
		# positions via the (?:^|/) alternation.
		$script:RegexConsecutiveSlashes = New-Object System.Text.RegularExpressions.Regex `
			-ArgumentList '/{2,}', $RegexOpts
		$script:RegexTrailingSlashes = New-Object System.Text.RegularExpressions.Regex `
			-ArgumentList '/+$', $RegexOpts
	}

	if ($null -eq $script:ExclusionRegexCache) {
		$script:ExclusionRegexCache = @{}
	}

	if ($null -eq $script:InclusionRegexCache) {
		$script:InclusionRegexCache = @{}
	}

	# Translates PowerShell -like wildcard syntax to regex equivalents
	# so exclude patterns support *, ?, and [abc] character ranges.
	function ConvertFrom-WildcardToRegex {
		param([string]$Pattern)
		$Result = New-Object System.Text.StringBuilder
		for ($i = 0; $i -lt $Pattern.Length; $i++) {
			$Char = $Pattern[$i]
			switch ($Char) {
				'*' { $null = $Result.Append('.*') }
				'?' { $null = $Result.Append('.') }
				'[' {
					$Close = $Pattern.IndexOf(']', $i + 1)
					if ($Close -gt $i) {
						$null = $Result.Append($Pattern.Substring($i, $Close - $i + 1))
						$i = $Close
					} else {
						$null = $Result.Append([regex]::Escape($Char))
					}
				}
				default { $null = $Result.Append([regex]::Escape($Char)) }
			}
		}
		return $Result.ToString()
	}

	$CompiledExclusions = New-Object System.Collections.Generic.List[PSCustomObject]
	foreach ($Folder in $ExcludeFolder) {
		$Normalized = $script:RegexBackslash.Replace($Folder, '/')
		$Normalized = $script:RegexConsecutiveSlashes.Replace($Normalized, '/')
		$Normalized = $script:RegexTrailingSlashes.Replace($Normalized, '')

		if (-not $script:ExclusionRegexCache.ContainsKey($Normalized)) {
			$Converted = ConvertFrom-WildcardToRegex -Pattern $Normalized
			# Universal exclusion regex: (?:^|/){pattern}(?:/.*)?$
			# Matches the pattern at any segment boundary (start of string or
			# after /) and optionally matches descendant paths (/ followed by
			# anything). Handles absolute (/archive), relative (data/reports),
			# and bare name (temp) patterns with a single expression.
			$RegexOpts = [System.Text.RegularExpressions.RegexOptions]'IgnoreCase, Compiled'
			$script:ExclusionRegexCache[$Normalized] = New-Object `
				System.Text.RegularExpressions.Regex `
				-ArgumentList "(?:^|/)$Converted(?:/.*)?$", $RegexOpts
		}

		$null = $CompiledExclusions.Add([PSCustomObject]@{
			Pattern = $Normalized
			Regex   = $script:ExclusionRegexCache[$Normalized]
		})
	}

	function Test-FolderExclusion {
		param([string]$Path)

		if (-not $Path -or $CompiledExclusions.Count -eq 0) {
			return $null
		}

		$NormalizedPath = $script:RegexBackslash.Replace($Path, '/')
		$NormalizedPath = $script:RegexConsecutiveSlashes.Replace($NormalizedPath, '/')
		$NormalizedPath = $script:RegexTrailingSlashes.Replace($NormalizedPath, '')

		foreach ($Exclusion in $CompiledExclusions) {
			if ($Exclusion.Regex.IsMatch($NormalizedPath)) {
				return $Exclusion.Pattern
			}
		}

		return $null
	}

	$IncludeFolderIsDefault = (
		$IncludeFolder.Count -eq 1 -and $IncludeFolder[0] -eq '*'
	)

	$CompiledInclusions = New-Object System.Collections.Generic.List[PSCustomObject]
	if (-not $IncludeFolderIsDefault) {
		foreach ($Folder in $IncludeFolder) {
			$Normalized = $script:RegexBackslash.Replace($Folder, '/')
			$Normalized = $script:RegexConsecutiveSlashes.Replace($Normalized, '/')
			$Normalized = $script:RegexTrailingSlashes.Replace($Normalized, '')

			if (-not $script:InclusionRegexCache.ContainsKey($Normalized)) {
				$Converted = ConvertFrom-WildcardToRegex -Pattern $Normalized
				$RegexOpts = [System.Text.RegularExpressions.RegexOptions]'IgnoreCase, Compiled'
				$script:InclusionRegexCache[$Normalized] = New-Object `
					System.Text.RegularExpressions.Regex `
					-ArgumentList "(?:^|/)$Converted(?:/.*)?$", $RegexOpts
			}

			$null = $CompiledInclusions.Add([PSCustomObject]@{
				Pattern = $Normalized
				Regex   = $script:InclusionRegexCache[$Normalized]
			})
		}
	}

	function Test-FolderInclusion {
		param([string]$Path)

		if ($IncludeFolderIsDefault -or $CompiledInclusions.Count -eq 0) {
			return $true
		}

		if (-not $Path) { return $true }

		$NormalizedPath = $script:RegexBackslash.Replace($Path, '/')
		$NormalizedPath = $script:RegexConsecutiveSlashes.Replace($NormalizedPath, '/')
		$NormalizedPath = $script:RegexTrailingSlashes.Replace($NormalizedPath, '')

		foreach ($Inclusion in $CompiledInclusions) {
			if ($Inclusion.Regex.IsMatch($NormalizedPath)) {
				return $true
			}
		}

		return $false
	}

	# --- Scan state ---

	$ErrorList = New-Object System.Collections.Generic.List[string]
	$ScanMode = $null
	$ScanPath = $null

	# --- NEA validation (early return on failure) ---

	$TargetFiler = $FilerLookup[$FilerSerial]

	if (-not $TargetFiler) {
		$ErrorMsg = Format-ErrorMessage `
			-Action "FolderDepth scan" `
			-Context @{vol = $VolumeName; filer = $FilerSerial}
		Write-Error $ErrorMsg -ErrorAction Continue

		Write-Output (New-SubfolderReportObject `
			-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
			-ScanMode $ScanMode -ErrorText $ErrorMsg)
		return
	}

	$Hostname = $TargetFiler.description

	if ($TargetFiler.status.offline) {
		$ErrorMsg = Format-ErrorMessage `
			-Action "FolderDepth scan" `
			-Context @{filer = $Hostname; status = "offline"}
		Write-Error $ErrorMsg -ErrorAction Continue

		Write-Output (New-SubfolderReportObject `
			-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
			-ScanMode $ScanMode -ErrorText $ErrorMsg)
		return
	}

	# --- Access method resolution (share prioritization, scan mode, connectivity) ---

	$AccessMethod = Get-VolumeAccessMethod `
		-NmcHostname $NmcHostname `
		-UserName $UserName `
		-Password $Password `
		-VolumeGuid $VolumeGuid `
		-FilerSerialNumber $FilerSerial

	if (-not $AccessMethod.Available) {
		$ErrorMsg = Format-ErrorMessage `
			-Action "FolderDepth scan" `
			-Context @{
				host   = $Hostname
				reason = "No usable share or reachable interface"
			}
		Write-Error $ErrorMsg -ErrorAction Continue

		Write-Output (New-SubfolderReportObject `
			-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
			-ScanMode $ScanMode -ErrorText $ErrorMsg)
		return
	}

	$ScanMode = $AccessMethod.ScanMode
	$ShareSelect = [PSCustomObject]@{ name = $AccessMethod.ShareName }
	$HostIP = $AccessMethod.HostIP

	$RootPath = $ShareSelect.name + "/"
	$SubfolderList = New-Object "System.Collections.Generic.List[String]"
	$null = $SubfolderList.Add("/")

	# --- DataAPI scan ---

	if ($ScanMode -eq "DataAPI") {
		try {
			$CurrentDepthFolders = New-Object System.Collections.Generic.List[string]
			$null = $CurrentDepthFolders.Add("/")

			for ($DepthCount = 0; $DepthCount -lt $FolderDepth; $DepthCount++) {
				$NextDepthFolders = New-Object System.Collections.Generic.List[string]

				foreach ($ThisFolder in $CurrentDepthFolders) {
					$MatchedExclusion = Test-FolderExclusion -Path $ThisFolder
					if ($MatchedExclusion) {
						Write-Verbose (
							"Excluding path '$ThisFolder' " +
							"(matched exclusion pattern: '$MatchedExclusion') - skipping subfolder scan"
						)
						continue
					}

					$ScanPath = $ShareSelect.name + $ThisFolder

					Write-Debug (
						"Getting DataAPI folder list " +
						"(Depth: $DepthCount, ShareName: $($ShareSelect.name), Path: $ThisFolder)..."
					)

					$FolderContentsParams = @{
						Hostname    = $HostIP
						ShareName   = $ShareSelect.name
						Path        = $ThisFolder
						UserName    = $UserName
						Password    = $Password
						ErrorAction = 'Stop'
					}
					$Result = Get-NasuniDataApiFolderContents @FolderContentsParams

					$Directories = $Result.items | Where-Object type -eq directory
					foreach ($Dir in $Directories) {
						if ($Dir.name) {
							$NewFolderPath = $ThisFolder + $Dir.name + "/"
							$MatchedExclusion = Test-FolderExclusion -Path $NewFolderPath
							if ($MatchedExclusion) {
								Write-Verbose "Excluding path '$NewFolderPath' (matched exclusion pattern: '$MatchedExclusion')"
							} else {
								$null = $NextDepthFolders.Add($NewFolderPath)
								if (Test-FolderInclusion -Path $NewFolderPath) {
									$null = $SubfolderList.Add($NewFolderPath)
								} else {
									Write-Verbose "Skipping path '$NewFolderPath' (did not match any inclusion pattern)"
								}
							}
						}
					}
				}

				$CurrentDepthFolders = $NextDepthFolders
			}
		} catch {
			Write-Warning "DataAPI call failed, falling back to CIFS mode: $($_.Exception.Message)"
			$ScanMode = "CIFS"
		}
	}

	# --- CIFS scan ---

	if ($ScanMode -eq "CIFS") {
		try {
			$ScanPath = "\\$HostIP\" + ($RootPath -replace "/", "\")
			$EscapedScanPath = [RegEx]::Escape($ScanPath)

			$CurrentDepthFolders = New-Object System.Collections.Generic.List[string]
			$null = $CurrentDepthFolders.Add($ScanPath)

			$ConsecutiveErrors = New-Object System.Collections.Generic.List[string]
			$ConsecutiveErrorThreshold = 3

			for ($DepthCount = 0; $DepthCount -lt $FolderDepth; $DepthCount++) {
				$NextDepthFolders = New-Object System.Collections.Generic.List[string]

				foreach ($ParentFolder in $CurrentDepthFolders) {
					$ParentRelative = $ParentFolder -replace $EscapedScanPath, ""

					if ($ParentRelative) {
						$MatchedExclusion = Test-FolderExclusion -Path $ParentRelative
						if ($MatchedExclusion) {
							Write-Verbose (
								"Excluding path '$ParentRelative' " +
								"(matched exclusion pattern: '$MatchedExclusion') " +
								"- skipping subfolder scan"
							)
							continue
						}
					}

					try {
						$Children = @(
							Get-ChildItem -LiteralPath $ParentFolder `
								-Directory -Force -ErrorAction Stop
						)
						$ConsecutiveErrors.Clear()
					} catch {
						$ErrorMsg = $_.Exception.Message
						$null = $ConsecutiveErrors.Add($ErrorMsg)

						Write-Debug (
							"CIFS folder list failed for " +
							"'$ParentFolder': $ErrorMsg"
						)

						if ($ConsecutiveErrors.Count -ge $ConsecutiveErrorThreshold) {
							$Window = $ConsecutiveErrors.GetRange(
								$ConsecutiveErrors.Count - $ConsecutiveErrorThreshold,
								$ConsecutiveErrorThreshold
							)
							if ((@($Window | Select-Object -Unique)).Count -eq 1) {
								throw (
									"Subfolder scan aborted: " +
									"$ConsecutiveErrorThreshold consecutive " +
									"folder listings failed with the same " +
									"error: $ErrorMsg"
								)
							}
						}
						continue
					}

					foreach ($Child in $Children) {
						$ChildRelative = $Child.FullName -replace $EscapedScanPath, ""

						$MatchedExclusion = Test-FolderExclusion -Path $ChildRelative
						if ($MatchedExclusion) {
							Write-Verbose (
								"Excluding path '$ChildRelative' " +
								"(matched exclusion pattern: '$MatchedExclusion')"
							)
							continue
						}

						$null = $NextDepthFolders.Add($Child.FullName)

						if (Test-FolderInclusion -Path $ChildRelative) {
							$null = $SubfolderList.Add($ChildRelative)
						} else {
							Write-Verbose (
								"Skipping path '$ChildRelative' " +
								"(did not match any inclusion pattern)"
							)
						}
					}
				}

				$CurrentDepthFolders = $NextDepthFolders
			}
		} catch {
			$ErrorMsg = Format-ErrorMessage `
				-Action "FolderDepth scan ($ScanMode)" `
				-Context @{host = $Hostname; ip = $HostIP; path = $ScanPath} `
				-Exception $_
			Write-Error $ErrorMsg -ErrorAction Continue
			$null = $ErrorList.Add($ErrorMsg)
		}
	}

	# --- Normalize and process subfolders ---

	$SubfolderList = $SubfolderList.Replace("/", "\").TrimStart("\").TrimEnd("\") |
		ForEach-Object { "\$_" } |
		Where-Object { $_ } |
		Sort-Object

	Write-Verbose (
		"Got $($SubfolderList.Count) subfolders for $Hostname " +
		"with IP $HostIP at path $ScanPath using $ScanMode."
	)

	if (-not $SubfolderList) {
		Write-Output (New-SubfolderReportObject `
			-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
			-ScanMode $ScanMode -ErrorText ($ErrorList -join "; "))
		return
	}

	$SubfolderIndex = 0
	$SubfolderCount = $SubfolderList.Count
	Write-HostMessage `
		"Processing $SubfolderCount subfolders for volume '$VolumeName'..." `
		-Tags 'NasuniVolumeReport'

	foreach ($ThisPath in $SubfolderList) {
		$SubfolderIndex++

		$MatchedExclusion = Test-FolderExclusion -Path $ThisPath

		if ($MatchedExclusion) {
			Write-Verbose "Excluding path '$ThisPath' (matched exclusion pattern: '$MatchedExclusion')"
			continue
		}

		if (-not (Test-FolderInclusion -Path $ThisPath)) {
			Write-Verbose "Skipping path '$ThisPath' (did not match any inclusion pattern)"
			continue
		}

		$SubfolderPercent = [math]::Floor(
			($SubfolderIndex / $SubfolderCount) * 100
		)
		$ProgressParams = @{
			Id              = $script:ProgressIds.SubfolderReport
			ParentId        = $script:ProgressIds.VolumeReport
			Activity        = "Scanning subfolders for '$VolumeName'"
			Status          = "$ThisPath ($SubfolderIndex of $SubfolderCount)"
			PercentComplete = $SubfolderPercent
		}
		Write-Progress @ProgressParams

		$PathInfoParams = @{
			UserName            = $UserName
			Password            = $Password
			NmcHostname         = $NmcHostname
			Volume_Guid         = $VolumeFilerGuid
			Filer_Serial_Number = $FilerSerial
			Path                = $ThisPath
			ErrorAction         = 'Stop'
		}
		try {
			$Result = Get-NasuniPathInfo @PathInfoParams
		} catch {
			$RootMessage = Get-RootErrorMessage $_
			if (-not $RootMessage) {
				$RootMessage = "Path info failed for path '$ThisPath'"
			}
			$ErrorText = "Volume '${VolumeName}': $RootMessage"
			Write-Warning $ErrorText
			Write-Output (New-SubfolderReportObject `
				-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
				-Path $ThisPath -ScanMode $ScanMode -ErrorText $ErrorText)
			continue
		}

		$Bytes = $Result.size

		$TBytes = $null
		$SizeFriendly = $null

		if ("$Bytes" -ne "") {
			$TBytes = ConvertTo-TBString -Bytes $Bytes
			$SizeFriendly = Get-FriendlySizeFromBytes -Bytes $Bytes
		}

		Write-Output (New-SubfolderReportObject `
			-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
			-Path $Result.path -TB $TBytes -Size $SizeFriendly -Bytes $Bytes `
			-ScanMode $ScanMode -ErrorText ($ErrorList -join "; "))

		$ErrorList = New-Object System.Collections.Generic.List[string]
	}

	$ProgressParams = @{
		Id        = $script:ProgressIds.SubfolderReport
		ParentId  = $script:ProgressIds.VolumeReport
		Activity  = "Scanning subfolders"
		Completed = $true
	}
	Write-Progress @ProgressParams

	if ($ErrorList.Count -gt 0) {
		Write-Output (New-SubfolderReportObject `
			-VolumeName $VolumeName -VolumeGuid $VolumeGuid `
			-ScanMode $ScanMode -ErrorText ($ErrorList -join "; "))
	}
}
