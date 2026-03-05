function Resolve-ExportPath {
	<#
	.SYNOPSIS
		Validates and normalizes an export file path.

	.DESCRIPTION
		Resolves relative paths (including ~ and bare filenames)
		to fully-qualified paths, validates or corrects the file
		extension, and creates parent directories as needed.

		Designed as a fail-fast guard for the Export-Nasuni*
		functions so path problems surface before any API work.

	.PARAMETER Path
		The file path to validate and normalize.

	.PARAMETER RequiredExtension
		The expected file extension including the leading dot
		(e.g. '.csv', '.xlsx').

	.OUTPUTS
		System.String. The fully-qualified, validated file path.
	#>

	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$Path,

		[Parameter(Mandatory = $true)]
		[string]$RequiredExtension
	)

	if ([System.IO.Path]::IsPathRooted($Path)) {
		$Path = [System.IO.Path]::GetFullPath($Path)
	} else {
		try {
			$Resolver = $ExecutionContext.SessionState.Path
			$Path = $Resolver.GetUnresolvedProviderPathFromPSPath(
				$Path
			)
		} catch {
			$Path = [System.IO.Path]::GetFullPath(
				[System.IO.Path]::Combine(
					[Environment]::CurrentDirectory, $Path
				)
			)
		}
	}

	if (Test-Path -LiteralPath $Path -PathType Container) {
		throw (
			"The export path '$Path' is a directory. " +
			"Please provide a full file path including " +
			"a filename."
		)
	}

	if ($Path[-1] -eq [System.IO.Path]::DirectorySeparatorChar -or
		$Path[-1] -eq [System.IO.Path]::AltDirectorySeparatorChar) {
		throw (
			"The export path '$Path' ends with a directory " +
			"separator. Please provide a path that includes " +
			"a filename."
		)
	}

	$Extension = [System.IO.Path]::GetExtension($Path)

	if ([string]::IsNullOrEmpty($Extension)) {
		$Path = $Path + $RequiredExtension
		Write-Verbose (
			"No file extension specified; " +
			"using '${RequiredExtension}': $Path"
		)
	} elseif ($Extension -ne $RequiredExtension) {
		$Path = [System.IO.Path]::ChangeExtension(
			$Path, $RequiredExtension
		)
		Write-Warning (
			"File extension '$Extension' is not valid for " +
			"this export type; changed to " +
			"'${RequiredExtension}': $Path"
		)
	}

	$ParentDir = [System.IO.Path]::GetDirectoryName($Path)

	if ($ParentDir -and
		-not (Test-Path -LiteralPath $ParentDir -PathType Container)) {
		$null = New-Item -ItemType Directory `
			-Path $ParentDir -Force
		Write-Verbose "Created output directory: $ParentDir"
	}

	return $Path
}
