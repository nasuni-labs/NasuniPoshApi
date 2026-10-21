function Get-NasuniVolumeReport {
	<#
	.SYNOPSIS
		Generates a comprehensive volume report for all volumes in a
		Nasuni Management Console.

	.DESCRIPTION
		Retrieves volume information from the NMC and generates detailed
		reports including protected size, write cache size, snapshot
		version information, and optional subfolder-level reporting.

		For each volume the function:
		1. Builds a snapshot version table across all Nasuni Edge
		   Appliances (NEAs)
		2. Calculates protected bytes and write cache bytes
		3. Optionally estimates pending data (-IncludePending)
		4. Optionally scans subfolders (FolderDepth > 0) via DataAPI or
		   CIFS, selecting the best NEA and network interface

		When -IncludePending is specified, the report includes a
		best-effort estimate of data that has been protected via
		Phase 1 (data) snapshots but not yet committed via Phase 2
		(metadata) snapshots. See .NOTES for background and caveats.

		Outputs PSTypeName "NasuniVolumeReport" objects (and
		"NasuniSubFolderReport" when FolderDepth > 0).

	.PARAMETER PageSize
		Number of items per API page. When omitted or 0, the
		API chooses its default page size. Alias: -Limit.

	.PARAMETER First
		Return only the first N items from the API. Stops
		pagination early for efficiency.

	.PARAMETER Last
		Return only the last N items from the API. Calculates
		the correct offset to avoid fetching the full dataset.

	.PARAMETER UserName
		NMC API username. If omitted you will be prompted. Supply this
		parameter to enable DPAPI-backed credential caching.

	.PARAMETER Password
		NMC API password. Prefer omitting to use credential caching.

	.PARAMETER NmcHostname
		DNS name or IP address of the Nasuni Management Console.

	.PARAMETER FolderDepth
		Subfolder scan depth. 0 = volume-level only (default). Values
		> 0 enable subfolder scanning via DataAPI or CIFS, generating
		additional NasuniSubFolderReport objects.

	.PARAMETER ExcludeFolder
		Folder patterns to exclude from subfolder scanning. Default:
		".nasuni". Supports full paths (/folder), partial paths
		(subfolder/name), folder names, and PowerShell wildcards.
		Always include ".nasuni" in your exclusion list. Exclusions
		are applied after IncludeFolder.

	.PARAMETER IncludeFolder
		Folder patterns to include in subfolder scanning. Default:
		"*" (all folders). Supports the same pattern syntax as
		ExcludeFolder. A folder must match at least one include
		pattern to be scanned. Include is evaluated before Exclude.

	.PARAMETER IncludeVolume
		Volume name or GUID patterns to include in the report.
		Default: "*" (all volumes). Supports PowerShell wildcards.
		Matched case-insensitively against both volume name and
		GUID. Include is evaluated before ExcludeVolume.

	.PARAMETER ExcludeVolume
		Volume name or GUID patterns to exclude from the report.
		Supports PowerShell wildcards. Matched case-insensitively
		against both volume name and GUID. Applied after
		IncludeVolume.

	.PARAMETER IncludeShare
		Share name patterns to include when selecting shares for
		subfolder scanning. Default: "*" (all shares). Supports
		PowerShell wildcards. Include is evaluated before
		ExcludeShare.

	.PARAMETER ExcludeShare
		Share name patterns to exclude when selecting shares for
		subfolder scanning. Supports PowerShell wildcards. Applied
		after IncludeShare.

	.PARAMETER NoRetry
		Disables retry logic for network errors. Fails immediately on
		first error instead of retrying with exponential backoff.

	.PARAMETER MaxRetries
		Maximum retry attempts for network errors. Default: 4.

	.PARAMETER RetryDelay
		Initial retry delay in milliseconds. Doubles each retry.
		Default: 1000.

	.PARAMETER IncludePending
		Enables best-effort estimation of pending data. Pending data
		is data that has completed a Phase 1 (data) snapshot and been
		pushed to cloud storage, but has not yet been committed as a
		new version via Phase 2 (metadata) snapshot. This estimate is
		a lower bound derived from per-NEA differentials and should
		be treated as directional, not exact. See .NOTES for the full
		algebra and known limitations.

	.EXAMPLE
		Get-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin

		Volume-level report only (no subfolder scanning).

	.EXAMPLE
		Get-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -FolderDepth 2 `
			-ExcludeFolder ".nasuni", "System Volume Information"

		Report with subfolder scanning to depth 2.

	.EXAMPLE
		Get-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin `
			-IncludeVolume "ProjectData_*", "Archive_*"

		Report only volumes whose names start with "ProjectData_"
		or "Archive_".

	.EXAMPLE
		Get-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -ExcludeVolume "Test_*" `
			-FolderDepth 1 -ExcludeShare "admin$"

		Report all volumes except those starting with "Test_",
		scanning subfolders but skipping shares named "admin$".

	.EXAMPLE
		Get-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -FolderDepth 1 |
			Export-Csv -Path volume_report.csv -NoTypeInformation

		Export volume report with depth 1 subfolder scanning to CSV.

	.EXAMPLE
		Get-NasuniVolumeReport -NmcHostname nmc.example.com `
			-UserName admin -IncludePending

		Volume-level report with best-effort pending data estimation.
		Adds Pending Est TB/Size/Bytes and Pending Server Count/List
		properties to the output.

	.OUTPUTS
		PSCustomObject (PSTypeName: NasuniVolumeReport) per volume with
		Volume Name, Protected/WriteCache sizes (TB, friendly, bytes),
		server counts/lists, Version, Version Timestamp, Volume Guid.
		When -IncludePending is specified, also includes Pending Est
		TB/Size/Bytes and Pending Server Count/List.

		PSCustomObject (PSTypeName: NasuniSubFolderReport) per subfolder
		with Volume Name, Path, TB, Size, Bytes, Volume Guid, ScanMode,
		and Error properties.

	.NOTES
		PROTECTED BYTES

		Protected bytes come from the highest snapshot version's
		adjusted size (accessible_data - data_not_yet_protected) using
		the NEA with the minimum adjusted size for that version. Write
		cache is the sum of data_not_yet_protected across all NEAs.

		PENDING DATA ESTIMATION (-IncludePending)

		Background: Nasuni snapshots occur in two phases. Phase 1
		(P1 / data snapshot) pushes file data to cloud object storage.
		Phase 2 (P2 / metadata snapshot) commits metadata and creates
		a new version number. Only one NEA per volume can perform P2
		at a time, and it must hold the volume lock. Other NEAs can
		ingest data and perform P1 snapshots independently.

		The problem: Between P1 and P2, data is physically safe in the
		cloud but invisible to version-based accounting. Each NEA only
		knows its own snapshot version. The API field accessible_data
		includes P1'd data, but data_not_yet_protected may or may not
		still include it. No API field exposes the true committed size
		for a given version. Each NEA sees only its own perspective.

		The algebra:

		  AdjustedSize = accessible_data - data_not_yet_protected

		For each snapshot version, the NEA with the minimum
		AdjustedSize is selected as the reference - it is the closest
		approximation to the true committed size for that version.

		  PendingBytes = AdjustedSize - min(AdjustedSize)

		Note: the data_not_yet_protected terms cancel algebraically,
		so PendingBytes depends only on the difference in AdjustedSize
		between each NEA and the reference.

		Limitations:
		- The reference NEA's own pending data is always zero because
		  it is the baseline by definition.
		- If ALL NEAs have pending data, the estimate is a lower bound
		  because the reference itself is inflated.
		- Single-NEA volumes always report zero pending data.
		- The estimate is most accurate when at least one NEA is idle
		  (no active writes or P1 snapshots), so its AdjustedSize
		  equals the true committed size.
		- Values are best-effort estimates, not measurements. Use for
		  directional insight during migrations, not for billing or
		  compliance.

		NEA SELECTION (subfolder scanning)

		NEA selection prioritizes highest snapshot version, then mobile
		shares, then hide_unreadable=false + authall=true. Uses
		hashtable lookups for O(1) performance.

	.LINK
		Export-NasuniVolumeReport

	.LINK
		Get-NasuniPathInfo

	.LINK
		Get-NasuniDataApiFolderContents

	.LINK
		Get-FriendlySizeFromBytes

	.LINK
		Test-NasuniEdgeAppliance
	#>
	[CmdletBinding()]
	param (
		[Alias('Limit')]
		[int]$PageSize = 0,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$First,

		[ValidateRange(1, [int]::MaxValue)]
		[int]$Last,

		[string]$UserName,

		[string]$Password,

		[Parameter(Mandatory = $true)]
		[string]$NmcHostname,

		[int]$FolderDepth = 0,

		[string[]]$ExcludeFolder = ".nasuni",

		[string[]]$IncludeFolder = "*",

		[string[]]$IncludeVolume = "*",

		[string[]]$ExcludeVolume,

		[string[]]$IncludeShare = "*",

		[string[]]$ExcludeShare,

		[switch]$NoRetry,

		[int]$MaxRetries = 4,

		[int]$RetryDelay = 1000,

		[switch]$IncludePending
	)

	if (-not $UserName) {
		$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
	}
	if (-not $Password -and $UserName) {
		$Password = Resolve-PasswordString -UserName $UserName
	}

	try {
		$ReportStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
	
		Write-HostMessage "Getting all volumes from '$NmcHostname'..." -Tags 'NasuniVolumeReport'
		
		$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
		$GetParams = @{
			NmcHostname = $NmcHostname
			UserName    = $UserName
			Password    = $Password
			PageSize    = $PageSize
			Raw         = $true
			ErrorAction = 'Stop'
		}
		if ($First) { $GetParams['First'] = $First }
		if ($Last)  { $GetParams['Last']  = $Last }
		$AllVolumes = Get-NasuniVolume @GetParams
		Write-Debug "Volumes Get time: $($Stopwatch.Elapsed)"

		$TotalVolumeCount = @($AllVolumes).Count

		$VolumeFilterActive = (
			($IncludeVolume.Count -ne 1 -or $IncludeVolume[0] -ne '*') -or
			$ExcludeVolume
		)

		if ($VolumeFilterActive) {
			$AllVolumes = @($AllVolumes | Where-Object {
				$VolName = $_.name
				$VolGuid = $_.guid
				$Included = $false
				foreach ($P in $IncludeVolume) {
					if ($VolName -like $P -or $VolGuid -like $P) {
						$Included = $true
						break
					}
				}
				if (-not $Included) { return $false }
				foreach ($P in $ExcludeVolume) {
					if ($VolName -like $P -or $VolGuid -like $P) {
						return $false
					}
				}
				return $true
			})

			Write-HostMessage (
				"Volume filter applied: $(@($AllVolumes).Count) of " +
				"$TotalVolumeCount volumes selected."
			) -Tags 'NasuniVolumeReport'
		}

		Write-HostMessage "Getting all NEAs from '$NmcHostname'..." -Tags 'NasuniVolumeReport'
		
		$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
		$FilerLookup = Get-FilerLookup `
			-NmcHostname $NmcHostname `
			-UserName $UserName -Password $Password `
			-Limit $PageSize
		Write-Debug "NEAs Get time: $($Stopwatch.Elapsed)"
			
		$VolumeCount = @($AllVolumes).Count

		Write-HostMessage "Processing $VolumeCount volumes..." -Tags 'NasuniVolumeReport'
		
		$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
		$VolumeIndex = 0
		
		foreach ($Volume in $AllVolumes) {
			$VolumeIndex++
			$VolumePercent = [math]::Floor(
				($VolumeIndex / $VolumeCount) * 100
			)
			Write-Progress `
				-Id $script:ProgressIds.VolumeReport `
				-Activity "Processing $VolumeCount volumes" `
				-Status "$($Volume.name) ($VolumeIndex of $VolumeCount)" `
				-PercentComplete $VolumePercent

			$ThisVolInfo = Get-NasuniVolumeFilerSetting `
				-NmcHostname $NmcHostname `
				-UserName $UserName -Password $Password `
				-VolumeGuid $Volume.guid -Raw

			# Sample $ThisVolInfo.status
			#
			# accessible_data        : 9365
			# data_not_yet_protected : 0
			# first_snapshot         : 2021-06-02T17:51:19UTC
			# last_snapshot          : 2021-07-21T12:18:43UTC
			# last_snapshot_start    : 2021-07-21T12:18:40UTC
			# last_snapshot_end      : 2021-07-21T12:18:43UTC
			# last_snapshot_version  : 15
			# snapshot_status        : idle
			# snapshot_percent       : 0
			# ftp_dir_count          : 0
			# export_count           : 1
			# share_count            : 0

			$CalcVolInfo = New-Object System.Collections.Generic.List[PSCustomObject]
			$OffsetMinutes = [System.TimeZoneInfo]::Local.GetUtcOffset((Get-Date)).TotalMinutes

			foreach ($VolItem in $ThisVolInfo) {
				$Timestamp = $VolItem.status.last_snapshot

				try {
					if ($Timestamp -ne "No snapshots" -and "$Timestamp" -ne "") {
						$Timestamp = ([DateTime]::ParseExact(
							$VolItem.status.last_snapshot,
							"yyyy-MM-dd'T'HH:mm:ss'UTC'",
							$null
						)).AddMinutes($OffsetMinutes)
					}
				} catch {
					Write-Debug "Failed to decode last_snapshot timestamp '$Timestamp'"
					$Timestamp = $VolItem.status.last_snapshot
				}

				$null = $CalcVolInfo.Add([PSCustomObject]@{
					VolInfo             = $VolItem
					AccessibleData      = $VolItem.status.accessible_data
					DataNotYetProtected = $VolItem.status.data_not_yet_protected
					Timestamp           = $Timestamp
					Version             = $VolItem.status.last_snapshot_version
					AdjustedSize        = ($VolItem.status.accessible_data - $VolItem.status.data_not_yet_protected)
					PendingBytes        = $null
				})
			}
	
			# Categorize each CalcVolInfo item into parallel lists in one pass.
			# WriteCacheDataServers is populated here; PendingDataServers is
			# populated after PendingBytes is calculated (below).
			$VersionSet = New-Object 'System.Collections.Generic.HashSet[object]'
			$FilersWithoutSnapshots = New-Object System.Collections.Generic.List[string]
			$CalcVolInfoByVersion = @{}
			$WriteCacheDataServers = New-Object System.Collections.Generic.List[PSCustomObject]

			foreach ($Item in $CalcVolInfo) {
				$Version = $Item.Version
				if ($null -eq $Version) {
					$null = $FilersWithoutSnapshots.Add($Item.VolInfo.filer_serial_number)
				} else {
					$null = $VersionSet.Add($Version)
					if (-not $CalcVolInfoByVersion.ContainsKey($Version)) {
						$CalcVolInfoByVersion[$Version] = New-Object System.Collections.Generic.List[PSCustomObject]
					}
					$null = $CalcVolInfoByVersion[$Version].Add($Item)
				}

				if ($Item.VolInfo.status.data_not_yet_protected -gt 0) {
					$null = $WriteCacheDataServers.Add($Item)
				}
			}

			$SnapshotVersions = $VersionSet | Sort-Object -Descending

			if ($FilersWithoutSnapshots.Count -gt 0) {
				$FilerList = $FilersWithoutSnapshots -join ", "
				$ExclusionMsg = "excluded from snapshot version calculations"
				if ($IncludePending) {
					$ExclusionMsg += " and pending data calculations"
				}
				Write-Warning (
					"Volume '$($Volume.name)' has NEAs with no snapshots " +
					"(NEA serial numbers: $FilerList). These NEAs will be " +
					"$ExclusionMsg."
				)
			}
			if ($VersionSet.Count -eq 0) {
				Write-Warning (
					"Volume '$($Volume.name)' has no snapshots on any NEA. " +
					"Snapshot version table and protected size calculations will be skipped."
				)
			}

			$SnapshotVersionsTable = New-Object System.Collections.Generic.List[PSCustomObject]

			foreach ($ThisVersion in $SnapshotVersions) {
				$VersionVolInfos = $CalcVolInfoByVersion[$ThisVersion]
				$ThisVersionVolInfo = $VersionVolInfos |
					Sort-Object `
						@{Expression = {$_.AdjustedSize}; Ascending = $true}, `
						@{Expression = {$_.DataNotYetProtected}; Ascending = $true} |
					Select-Object -First 1

				$null = $SnapshotVersionsTable.Add([PSCustomObject]@{
					Version   = $ThisVersionVolInfo.Version
					Bytes     = $ThisVersionVolInfo.AdjustedSize
					Timestamp = $ThisVersionVolInfo.Timestamp
					Filer_Serial_Number = $ThisVersionVolInfo.VolInfo.filer_serial_number
				})
			}

			$HighestSnapshotVersionInfo = if ($SnapshotVersionsTable.Count -gt 0) {
				$SnapshotVersionsTable[0]
			} else { $null }

			if ($HighestSnapshotVersionInfo) {
				$HighestSnapshotVersion = $HighestSnapshotVersionInfo.Version
				$HighestSnapshotVersionTimestamp = $HighestSnapshotVersionInfo.Timestamp
				$HighestSnapshotVersionBytes = $HighestSnapshotVersionInfo.Bytes
			} else {
				$HighestSnapshotVersion = $null
				$HighestSnapshotVersionTimestamp = $null
				$HighestSnapshotVersionBytes = $null
			}

			Write-Debug "Version Table (Highest Version = $HighestSnapshotVersion):"
			Write-Debug ($SnapshotVersionsTable | Format-Table | Out-String)

			$ProtectedBytes = $HighestSnapshotVersionBytes
			
			if ($null -eq $ProtectedBytes) {
				$ProtectedBytes = 0
			}    

			$ProtectedTBytes = ConvertTo-TBString -Bytes $ProtectedBytes
			
			$ProtectedSizeFriendly = Get-FriendlySizeFromBytes -Bytes $ProtectedBytes

			Write-Debug "Cloud Protected Size: $ProtectedSizeFriendly"
		
			$WriteCacheServerCount = $WriteCacheDataServers.Count

			$WriteCacheServerList = $null
			
			if ($WriteCacheServerCount -gt 0) {
				$WriteCacheServerList = Get-UniqueServerDescriptions `
					-Servers $WriteCacheDataServers -FilerLookup $FilerLookup
			}

			Write-Debug "WriteCache Servers: ($WriteCacheServerCount) $WriteCacheServerList"

			$WriteCacheBytes = ($WriteCacheDataServers.VolInfo.status.data_not_yet_protected | Measure-Object -sum).sum
			$WriteCacheTBytes = ConvertTo-TBString -Bytes $WriteCacheBytes
			$WriteCacheSizeFriendly = Get-FriendlySizeFromBytes -Bytes $WriteCacheBytes
			
			if ($null -eq $WriteCacheSizeFriendly) {
				$WriteCacheSizeFriendly = 0
			}

			Write-Debug "WriteCache Size: $WriteCacheSizeFriendly"

			$SnapshotVersionsLookup = @{}
			foreach ($VersionInfo in $SnapshotVersionsTable) {
				$SnapshotVersionsLookup[$VersionInfo.version] = $VersionInfo
			}

			if ($IncludePending) {
				$PendingDataServers = New-Object System.Collections.Generic.List[PSCustomObject]

				foreach ($Item in $CalcVolInfo) {
					$ThisCalcVersion = $Item.Version
					if ($null -ne $ThisCalcVersion -and $SnapshotVersionsLookup.ContainsKey($ThisCalcVersion)) {
						$ThisCalcProtectedBytes = $SnapshotVersionsLookup[$ThisCalcVersion].Bytes
						$Item.PendingBytes = $Item.AccessibleData - $ThisCalcProtectedBytes - $Item.DataNotYetProtected
					}

					if ($Item.PendingBytes -gt 0) {
						$null = $PendingDataServers.Add($Item)
					}
				}

				$PendingServerCount = $PendingDataServers.Count

				$PendingServerList = $null
				
				if ($PendingServerCount -gt 0) {
					$PendingServerList = Get-UniqueServerDescriptions `
						-Servers $PendingDataServers -FilerLookup $FilerLookup
				}

				Write-Debug "Pending Data Servers: ($PendingServerCount) $PendingServerList"

				$PendingBytes = ($PendingDataServers.PendingBytes | Measure-Object -sum).sum
				$PendingTBytes = ConvertTo-TBString -Bytes $PendingBytes
				$PendingSizeFriendly = Get-FriendlySizeFromBytes -Bytes $PendingBytes
				if ($null -eq $PendingSizeFriendly) {
					$PendingSizeFriendly = 0
				}

				Write-Debug "Pending Size: $PendingSizeFriendly"
			}

			Write-Debug ($CalcVolInfo | Select-Object * -ExcludeProperty VolInfo | Format-Table | Out-String)

			$ReportObject = [ordered]@{
				PSTypeName                 = "NasuniVolumeReport"
				"Volume Name"              = $Volume.name
				"Write Cache TB"           = $WriteCacheTBytes
				"Protected TB"             = $ProtectedTBytes
				"Write Cache Size"         = $WriteCacheSizeFriendly
				"Protected Size"           = $ProtectedSizeFriendly
				"Write Cache Bytes"        = $WriteCacheBytes
				"Protected Bytes"          = $ProtectedBytes
				"Write Cache Server Count" = $WriteCacheServerCount
				"Write Cache Server List"  = $WriteCacheServerList
				"Version"                  = $HighestSnapshotVersion
				"Version Timestamp"        = $HighestSnapshotVersionTimestamp
				"Volume Guid"              = $Volume.guid
			}

			if ($IncludePending) {
				$ReportObject["Pending Est TB"]       = $PendingTBytes
				$ReportObject["Pending Est Size"]     = $PendingSizeFriendly
				$ReportObject["Pending Est Bytes"]    = $PendingBytes
				$ReportObject["Pending Server Count"] = $PendingServerCount
				$ReportObject["Pending Server List"]  = $PendingServerList
			}

			Write-Output ([PSCustomObject] $ReportObject)

			if ($FolderDepth -gt 0) {
				$FilerSerial = ($ThisVolInfo | Select-Object -First 1).filer_serial_number

				if ($HighestSnapshotVersionInfo) {
					$FilerSerial = $HighestSnapshotVersionInfo.filer_serial_number
				}

				$SelectedFilerInfo = $ThisVolInfo | Where-Object {
					$_.filer_serial_number -eq $FilerSerial
				} | Select-Object -First 1

				$CifsEnabled = $Volume.protocols.protocols -contains "CIFS"

				if (-not $CifsEnabled) {
					$SkipReason = "CIFS protocol is not enabled on this volume"
					Write-Warning (
						"Volume '$($Volume.name)': Subfolder scan is " +
						"not available on non-CIFS-enabled volumes. " +
						"Skipping subfolder report for this volume."
					)
					Write-Output (New-SubfolderReportObject `
						-VolumeName $Volume.name -VolumeGuid $Volume.guid `
						-Path "/" -ErrorText $SkipReason)
				} elseif ($SelectedFilerInfo.status.share_count -eq 0) {
					$SkipReason = "No CIFS shares on the selected NEA"
					Write-Warning (
						"Volume '$($Volume.name)' has no CIFS shares " +
						"on the selected NEA. Subfolder scanning " +
						"requires a CIFS or DataAPI-enabled share. " +
						"Skipping subfolder report for this volume."
					)
					Write-Output (New-SubfolderReportObject `
						-VolumeName $Volume.name -VolumeGuid $Volume.guid `
						-Path "/" -ErrorText $SkipReason)
				} else {
					$SubfolderParams = @{
						VolumeName         = $Volume.name
						VolumeGuid         = $Volume.guid
						VolumeFilerGuid    = ($ThisVolInfo | Select-Object -First 1).guid
						FilerSerial        = $FilerSerial
						FilerLookup        = $FilerLookup
						NmcHostname        = $NmcHostname
						UserName           = $UserName
						Password           = $Password
						FolderDepth        = $FolderDepth
						ExcludeFolder      = $ExcludeFolder
						IncludeFolder      = $IncludeFolder
						IncludeShare       = $IncludeShare
						NoRetry            = $NoRetry
						MaxRetries         = $MaxRetries
						RetryDelay         = $RetryDelay
					}
					if ($ExcludeShare) { $SubfolderParams['ExcludeShare'] = $ExcludeShare }
					Get-SubfolderReport @SubfolderParams
				}
			}

			Write-Debug "___"
		}

		Write-Progress `
			-Id $script:ProgressIds.VolumeReport `
			-Activity "Processing volumes" `
			-Completed
	
		Write-Debug "NEAs process time: $($Stopwatch.Elapsed)"

		$ReportStopwatch.Stop()
		Write-HostMessage (
			"Volume report completed " +
			"($VolumeCount volumes, " +
			"$($ReportStopwatch.Elapsed.ToString('mm\:ss')))."
		) -Tags 'NasuniVolumeReport'
	} catch {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: $($_.Exception.Message)"
		)
		$ErrorMessage = Format-ErrorMessage `
			-Action "Volume report" `
			-Context @{ nmc = $NmcHostname } `
			-Exception $_
		Write-Error $ErrorMessage
		return
	}
}
