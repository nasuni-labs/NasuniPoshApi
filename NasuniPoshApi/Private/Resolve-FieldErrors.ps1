function Resolve-FieldErrors {
	<#
	.SYNOPSIS
		Recursively extracts error messages from a nested NMC
		validation error object.

	.DESCRIPTION
		NMC validation errors can nest arbitrarily: each error
		object has a field name and either an error_messages
		array (leaf) or a nested errors array (branch). This
		function walks the tree and returns a single formatted
		string with the field path and all leaf messages.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 0, Mandatory = $true)]
		$FieldError,

		[Parameter(Position = 1)]
		[string]$ParentField = ""
	)

	$FieldName = $FieldError.field
	if ($FieldName -eq '__all__' -and $ParentField) {
		$DisplayField = $ParentField
	} elseif ($ParentField) {
		$DisplayField = "$ParentField.$FieldName"
	} else {
		$DisplayField = $FieldName
	}

	if ($FieldError.error_messages -and
		$FieldError.error_messages.Count -gt 0) {
		$Messages = $FieldError.error_messages -join "; "
		return "'$DisplayField' - $Messages"
	}

	if ($FieldError.errors -and
		$FieldError.errors.Count -gt 0) {
		$ChildResults = New-Object System.Collections.Generic.List[string]
		foreach ($Child in $FieldError.errors) {
			$ChildResult = Resolve-FieldErrors $Child $DisplayField
			if ($ChildResult) {
				$null = $ChildResults.Add($ChildResult)
			}
		}
		if ($ChildResults.Count -gt 0) {
			return $ChildResults -join "; "
		}
	}

	if ($DisplayField) {
		return "'$DisplayField'"
	}
}
