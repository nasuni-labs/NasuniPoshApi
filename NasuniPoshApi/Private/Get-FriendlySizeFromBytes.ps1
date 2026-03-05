function Get-FriendlySizeFromBytes {
	<#
	.SYNOPSIS
		Converts a byte count to a human-readable size string.

	.DESCRIPTION
		Converts a byte count into a readable format with an appropriate
		unit suffix (e.g. "1.500 GB", "500 MiB"). Supports binary
		(base 1024) and decimal (base 1000) modes. Automatically selects
		the largest unit that results in a value >= 1.0.

	.PARAMETER Bytes
		Number of bytes to convert. Can be positive or negative.

	.PARAMETER Unit
		Binary (base 1024, *iB) or Decimal (base 1000, *B).
		Default: "Decimal".

	.PARAMETER DecimalPlaces
		Decimal places to display. Ignored for byte (B) values.
		Default: 3.

	.EXAMPLE
		Get-FriendlySizeFromBytes -Bytes 1500000000
		# Returns "1.500 GB"

	.EXAMPLE
		Get-FriendlySizeFromBytes -Bytes 1610612736 -Unit Binary
		# Returns "1.500 GiB"

	.OUTPUTS
		String. Formatted size with unit (e.g. "1.500 GB").

	.NOTES
		Uses lazy-initialized $script:FriendlySizeUnits cache for
		performance across repeated calls. Binary uses IEC units
		(KiB, MiB, GiB); Decimal uses SI units (KB, MB, GB).
		Supports bytes through yottabytes.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 0, Mandatory = $true)]
		[int64]$Bytes,

		[ValidateSet("Binary", "Decimal")]
		[string]$Unit = "Decimal",

		[int]$DecimalPlaces = 3
	)

	if ($null -eq $script:FriendlySizeUnits) {
		$script:FriendlySizeUnits = @{
			Decimal = @{
				Base = 1000
				Bytes = @{
					"b" = [int64]1
					"KiB" = [int64]1KB
					"MiB" = [int64]1MB
					"GiB" = [int64]1GB
					"TiB" = [int64]1TB
					"PiB" = [int64]1PB
					"KB" = [int64]1000
					"MB" = [int64]1000000
					"GB" = [int64]1000000000
					"TB" = [int64]1000000000000
					"PB" = [int64]1000000000000000
				}
				Labels = @{
					1 = "B"
					2 = "KB"
					3 = "MB"
					4 = "GB"
					5 = "TB"
					6 = "PB"
					7 = "EB"
					8 = "ZB"
					9 = "YB"
				}
			}
			Binary = @{
				Base = 1024
				Bytes = @{
					"b" = [int64]1
					"KiB" = [int64]1KB
					"MiB" = [int64]1MB
					"GiB" = [int64]1GB
					"TiB" = [int64]1TB
					"PiB" = [int64]1PB
					"KB" = [int64]1KB
					"MB" = [int64]1MB
					"GB" = [int64]1GB
					"TB" = [int64]1TB
					"PB" = [int64]1PB
				}
				Labels = @{
					1 = "B"
					2 = "KiB"
					3 = "MiB"
					4 = "GiB"
					5 = "TiB"
					6 = "PiB"
					7 = "EiB"
					8 = "ZiB"
					9 = "YiB"
				}
			}
		}
	}
	
	[int]$UnitBase = $script:FriendlySizeUnits[$Unit].Base

	[int]$UnitMarker = 0
	$NewUnitCount = $Bytes

	do {
		$UnitCount = $NewUnitCount
		$UnitMarker++

		if ($UnitMarker -gt 9) {
			$UnitMarker = 9
			$UnitCount = "> $UnitBase"
			break
		}

		$NewUnitCount = $UnitCount / $UnitBase

		# Floor for positive, Ceiling for negative
		if ($NewUnitCount -gt 0) {
			[bool]$IsFullUnit = [math]::Floor($NewUnitCount) -ne 0
		} else {
			[bool]$IsFullUnit = [math]::Ceiling($NewUnitCount) -ne 0
		}
	} until (-not $IsFullUnit)

	$FriendlyUnit = $script:FriendlySizeUnits[$Unit].Labels[$UnitMarker]

	if ($FriendlyUnit -eq "B") {
		return "$([string]::Format("{0:N0}", $UnitCount)) $FriendlyUnit"
	}

	return (
		"$([string]::Format("{0:N$DecimalPlaces}", $UnitCount)) " +
		"$FriendlyUnit"
	)
}
