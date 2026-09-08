function Select-ImportWorkItems {
	<#
	.SYNOPSIS
		Maps Out-GridView row selections back to classified import work items.

	.DESCRIPTION
		Prefers `_import_row_index` stamped on picker rows so selection
		still works if Out-GridView returns copies instead of the same
		object instances. Falls back to reference equality when the
		index is not present.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		$ResolvedRows,

		[Parameter()]
		$Selected
	)

	if ($null -eq $Selected) {
		return @()
	}

	$SelectedArray = @($Selected)
	$ResolvedList = @($ResolvedRows)

	$SelectedIndexes = New-Object System.Collections.Generic.List[int]
	foreach ($Sel in $SelectedArray) {
		$IndexProp = $Sel.PSObject.Properties['_import_row_index']
		if ($IndexProp -and $null -ne $IndexProp.Value) {
			$SelectedIndexes.Add([int]$IndexProp.Value)
		}
	}

	if ($SelectedIndexes.Count -gt 0) {
		$Matched = New-Object System.Collections.Generic.List[object]
		for ($i = 0; $i -lt $ResolvedList.Count; $i++) {
			if ($SelectedIndexes.Contains($i)) {
				$Matched.Add($ResolvedList[$i])
			}
		}
		$WorkItems = @($Matched.ToArray())
	} else {
		$WorkItems = @($ResolvedList | Where-Object {
			$SelectedArray -contains $_.Row
		})
	}

	if ($SelectedArray.Count -gt 0 -and $WorkItems.Count -eq 0) {
		Write-Warning (
			'Interactive import: GridView selection did not match ' +
			'any classified rows.'
		)
	}

	$Rows = @($WorkItems | ForEach-Object { $_.Row })
	Write-ImportInteractiveSelection -SelectedRows $Rows `
		-Count (@($WorkItems).Count)

	return @($WorkItems)
}
