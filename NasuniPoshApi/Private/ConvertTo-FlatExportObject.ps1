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

		When -ExpandProperties lists a nested object (for
		example auth on a share), that object is replaced by
		its child properties. Scalar arrays under those
		children are joined with a semicolon.

		Expanding auth always emits seven sibling columns in
		this order: authall, ro_users, rw_users, deny_users,
		ro_groups, rw_groups, and deny_groups. Keys omitted by
		the NMC appear as blank cells. The nested auth property
		is omitted even when auth is null or missing.

	.PARAMETER InputObject
		The object to flatten. Accepts pipeline input.

	.PARAMETER PriorityFields
		Optional ordered list of property names that should
		appear first in the output. Fields that do not exist
		on the input object are silently skipped.

	.PARAMETER ExpandProperties
		Nested object property names to promote into sibling
		columns instead of compact JSON. The original nested
		property is omitted.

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

		[string[]]$PriorityFields,

		[string[]]$ExpandProperties
	)

	begin {
		$ShareAuthExpandColumns = @(
			'authall',
			'ro_users',
			'rw_users',
			'deny_users',
			'ro_groups',
			'rw_groups',
			'deny_groups'
		)
	}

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

		$ExpandSet = @{}
		if ($ExpandProperties) {
			foreach ($Exp in $ExpandProperties) {
				$ExpandSet[$Exp] = $true
			}
		}

		$AuthExpanded = $false
		$Flat = [ordered]@{}
		foreach ($Name in $Ordered) {
			$Value = $AllProps[$Name].Value
			if ($ExpandSet.ContainsKey($Name) -and $Name -eq 'auth') {
				$AuthProps = $null
				if ($null -ne $Value -and
					-not ($Value -is [ValueType]) -and
					-not ($Value -is [string])) {
					$AuthProps = $Value.PSObject.Properties
				}
				foreach ($ChildName in $ShareAuthExpandColumns) {
					$ChildProp = $null
					if ($null -ne $AuthProps) {
						$ChildProp = $AuthProps[$ChildName]
					}
					if ($null -eq $ChildProp) {
						$Flat[$ChildName] = $null
						continue
					}
					$ChildVal = $ChildProp.Value
					if ($null -eq $ChildVal -or
						$ChildVal -is [ValueType] -or
						$ChildVal -is [string]) {
						$Flat[$ChildName] = $ChildVal
					} elseif ($ChildVal -is [array]) {
						$Flat[$ChildName] = $ChildVal -join ';'
					} else {
						$Flat[$ChildName] = (
							$ChildVal |
								ConvertTo-Json -Compress -Depth 4
						)
					}
				}
				$AuthExpanded = $true
				continue
			}
			if ($ExpandSet.ContainsKey($Name) -and
				$null -ne $Value -and
				-not ($Value -is [ValueType]) -and
				-not ($Value -is [string])) {
				foreach ($Child in $Value.PSObject.Properties) {
					$ChildVal = $Child.Value
					if ($null -eq $ChildVal -or
						$ChildVal -is [ValueType] -or
						$ChildVal -is [string]) {
						$Flat[$Child.Name] = $ChildVal
					} elseif ($ChildVal -is [array]) {
						$Flat[$Child.Name] = $ChildVal -join ';'
					} else {
						$Flat[$Child.Name] = (
							$ChildVal |
								ConvertTo-Json -Compress -Depth 4
						)
					}
				}
				continue
			}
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

		if ($ExpandSet.ContainsKey('auth') -and -not $AuthExpanded) {
			foreach ($ChildName in $ShareAuthExpandColumns) {
				if (-not $Flat.Contains($ChildName)) {
					$Flat[$ChildName] = $null
				}
			}
			if ($Flat.Contains('auth')) {
				$Flat.Remove('auth')
			}
		}

		[PSCustomObject]$Flat
	}
}
