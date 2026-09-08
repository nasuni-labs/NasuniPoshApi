function Export-AsExcel {
	<#
	.SYNOPSIS
		Exports objects to an Excel (.xlsx) file via the ImportExcel
		module.

	.DESCRIPTION
		Thin wrapper around Export-Excel (from the ImportExcel module)
		that applies consistent formatting across all Nasuni export
		functions: tight-fit columns sized to content, frozen/bolded
		header row, and a named worksheet.

		If the ImportExcel module is not installed, a warning is
		written and no file is created.

	.PARAMETER InputObject
		The objects to export. Accepts pipeline input.

	.PARAMETER Path
		Full path for the output .xlsx file.

	.PARAMETER WorksheetName
		Name of the Excel worksheet tab. Default: "Sheet1".

	.OUTPUTS
		System.String. The path to the created Excel file, or $null
		if the ImportExcel module is not available.

	.LINK
		Export-NasuniVolumeReport

	.LINK
		Export-NasuniVolume

	.LINK
		Export-NasuniShare

	.LINK
		Export-NasuniFiler

	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true, ValueFromPipeline = $true)]
		[object[]]$InputObject,

		[Parameter(Mandatory = $true)]
		[string]$Path,

		[string]$WorksheetName = "Sheet1"
	)

	begin {
		$Collected = New-Object System.Collections.Generic.List[object]
	}

	process {
		foreach ($Item in $InputObject) {
			$null = $Collected.Add($Item)
		}
	}

	end {
		if ($Collected.Count -eq 0) {
			Write-Verbose "No objects to export to Excel."
			return
		}

		$Path = Resolve-ExportPath `
			-Path $Path -RequiredExtension '.xlsx'

		if (-not (Get-Module -ListAvailable -Name ImportExcel)) {
			Write-Warning (
				"ImportExcel module is not installed. " +
				"Excel export skipped. Run " +
				"Install-ExcelModule to install it, " +
				"or manually: Install-Module ImportExcel " +
				"-Scope CurrentUser"
			)
			return
		}

		Import-Module ImportExcel -Verbose:$false

		$ExcelParams = @{
			Path          = $Path
			FreezeTopRow  = $true
			BoldTopRow    = $true
			WorksheetName = $WorksheetName
			PassThru      = $true
			Verbose       = $false
		}
		$ExcelPackage = $Collected | Export-Excel @ExcelParams

		$Worksheet = $ExcelPackage.Workbook.Worksheets[$WorksheetName]
		if ($Worksheet.Dimension) {
			$StartCol = $Worksheet.Dimension.Start.Column
			$EndCol = $Worksheet.Dimension.End.Column
			$StartRow = $Worksheet.Dimension.Start.Row
			$EndRow = $Worksheet.Dimension.End.Row

			for ($Col = $StartCol; $Col -le $EndCol; $Col++) {
				$MaxLength = 0
				for ($Row = $StartRow; $Row -le $EndRow; $Row++) {
					$CellText = $Worksheet.Cells[$Row, $Col].Text
					if ($CellText) {
						foreach ($Line in ($CellText -split '\r?\n')) {
							if ($Line.Length -gt $MaxLength) {
								$MaxLength = $Line.Length
							}
						}
					}
				}
				$Worksheet.Column($Col).Width = $MaxLength + 2
			}
		}

		Close-ExcelPackage $ExcelPackage

		Write-HostMessage "Excel export saved to: $Path" -Tags 'ExportResult'
		return $Path
	}
}
