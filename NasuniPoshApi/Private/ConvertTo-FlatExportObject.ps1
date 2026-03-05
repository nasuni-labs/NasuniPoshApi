function ConvertTo-FlatExportObject {
	<#
	.SYNOPSIS
		Converts objects with complex properties into flat,
		CSV-safe objects with optional column reordering.

	.DESCRIPTION
		Accepts pipeline objects and returns new PSCustomObject
		instances where every property value is a scalar string
		suitable for Export-Csv or Export-Excel.

		Conversion rules:
		- Scalar values (string, int, bool, $null) pass through
		  unchanged.
		- Arrays of scalars are joined with a semicolon delimiter.
		- Nested objects and arrays of objects are serialized as
		  compact JSON (depth 4).

		When -PriorityFields is specified, those fields appear
		first in the output (in the order listed), followed by
		remaining fields in their original API order. The links
		property (HATEOAS navigation metadata) is always
		excluded because it contains API navigation URLs that
		are not useful in CSV or XLSX output.

	.PARAMETER InputObject
		The object to flatten. Accepts pipeline input.

	.PARAMETER PriorityFields
		Optional ordered list of property names that should
		appear first in the output. Fields that do not exist
		on the input object are silently skipped.

	.OUTPUTS
		PSCustomObject with all-scalar property values.

	.LINK
		Export-NasuniVolume

	.LINK
		Export-NasuniShare
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true, ValueFromPipeline = $true)]
		[object]$InputObject,

		[string[]]$PriorityFields
	)

	process {
		$AllProps = $InputObject.PSObject.Properties

		if ($PriorityFields) {
			$Ordered = New-Object System.Collections.Generic.List[string]
			foreach ($Field in $PriorityFields) {
				if ($AllProps[$Field]) { $Ordered.Add($Field) }
			}
			foreach ($Prop in $AllProps) {
				if ($Prop.Name -ne 'links' -and
					-not $Ordered.Contains($Prop.Name)) {
					$Ordered.Add($Prop.Name)
				}
			}
		} else {
			$Ordered = foreach ($Prop in $AllProps) {
				if ($Prop.Name -ne 'links') { $Prop.Name }
			}
		}

		$Flat = [ordered]@{}
		foreach ($Name in $Ordered) {
			$Value = $AllProps[$Name].Value
			if ($null -eq $Value -or $Value -is [ValueType] -or
				$Value -is [string]) {
				$Flat[$Name] = $Value
			} elseif ($Value -is [array] -and $Value.Count -gt 0 -and
				($Value[0] -is [ValueType] -or
				$Value[0] -is [string])) {
				$Flat[$Name] = $Value -join ';'
			} else {
				$Flat[$Name] = (
					$Value | ConvertTo-Json -Compress -Depth 4
				)
			}
		}
		[PSCustomObject]$Flat
	}
}
