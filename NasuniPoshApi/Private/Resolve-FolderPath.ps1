function Resolve-FolderPath {
	<#
	.SYNOPSIS
		Validates and normalizes a folder path.

	.DESCRIPTION
		Resolves relative paths (including ~ and bare folder names)
		to fully-qualified paths, validates the path does not point
		to an existing file, and creates the directory if it does
		not exist.

		Designed as a fail-fast guard for functions that need a
		validated output directory before doing expensive work.

	.PARAMETER Path
		The folder path to validate and normalize.

	.OUTPUTS
		System.String. The fully-qualified, validated folder path.
	#>

	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$Path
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

	if (Test-Path -LiteralPath $Path -PathType Leaf) {
		throw (
			"The folder path '$Path' points to an existing " +
			"file. Please provide a directory path."
		)
	}

	if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
		$null = New-Item -ItemType Directory `
			-Path $Path -Force
		Write-Verbose "Created output directory: $Path"
	}

	return $Path
}
