function New-SubfolderReportObject {
	<#
	.SYNOPSIS
		Creates a NasuniSubFolderReport PSCustomObject.

	.DESCRIPTION
		Factory helper that produces a consistently-shaped
		NasuniSubFolderReport object. Centralizes the property set
		so all callers emit identical object shapes.

	.PARAMETER VolumeName
		Display name of the volume.

	.PARAMETER VolumeGuid
		GUID of the volume.

	.PARAMETER Path
		Subfolder path (null for error-only reports).

	.PARAMETER TB
		Size in terabytes (formatted string).

	.PARAMETER Size
		Human-readable size string.

	.PARAMETER Bytes
		Raw byte count.

	.PARAMETER ScanMode
		Scan method used ("DataAPI", "CIFS", or $null).

	.PARAMETER ErrorText
		Error description string (maps to the "Error" property).

	.OUTPUTS
		PSCustomObject (PSTypeName: NasuniSubFolderReport).
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$VolumeName,

		[Parameter(Mandatory = $true)]
		[string]$VolumeGuid,

		$Path,

		$TB,

		$Size,

		$Bytes,

		$ScanMode,

		[string]$ErrorText
	)

	[PSCustomObject]@{
		PSTypeName    = "NasuniSubFolderReport"
		"Volume Name" = $VolumeName
		"Path"        = $Path
		"TB"          = $TB
		"Size"        = $Size
		"Bytes"       = $Bytes
		"Volume Guid" = $VolumeGuid
		ScanMode      = $ScanMode
		Error         = $ErrorText
	}
}
