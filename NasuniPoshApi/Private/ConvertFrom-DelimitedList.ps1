function ConvertFrom-DelimitedList {
	<#
	.SYNOPSIS
		Splits a semicolon-delimited CSV cell into a string array.

	.DESCRIPTION
		Used when share ACL parameters are supplied from Excel or
		CSV. A blank or whitespace-only value is unspecified
		(returns nothing). The whole cell #CLEAR (case-insensitive)
		is an empty list that the caller should send. Arrays pass
		through after each item is trimmed and empty pieces are
		dropped. A single string is split on ';' with the same
		trim and drop rules. Returns arrays via bare unary-comma
		output so Windows PowerShell 5.1 ConvertTo-Json emits a
		JSON array (not a value/Count object) for single-element
		lists.
	#>
	[CmdletBinding()]
	param (
		[Parameter(ValueFromPipeline = $true)]
		[AllowNull()]
		[AllowEmptyString()]
		[AllowEmptyCollection()]
		$InputObject
	)

	process {
		if ($null -eq $InputObject) {
			return
		}

		if (Test-ClearSentinel $InputObject) {
			# Bare unary-comma output (not Write-Output). Write-Output
			# wraps single-element arrays so Windows PowerShell 5.1
			# ConvertTo-Json emits {"value":[...],"Count":N} (a JSON
			# object). NMC auth lists require a JSON array.
			, ([string[]]@())
			return
		}

		$Parts = New-Object System.Collections.Generic.List[string]

		if ($InputObject -is [System.Array]) {
			if ($InputObject.Count -eq 0) {
				, ([string[]]@())
				return
			}
			foreach ($Item in $InputObject) {
				if ($null -eq $Item) {
					continue
				}
				$Text = [string]$Item
				if ($Text.IndexOf(';') -ge 0) {
					foreach ($Piece in $Text.Split(';')) {
						$Trimmed = $Piece.Trim()
						if ($Trimmed) {
							$Parts.Add($Trimmed)
						}
					}
				} else {
					$Trimmed = $Text.Trim()
					if ($Trimmed) {
						$Parts.Add($Trimmed)
					}
				}
			}
		} else {
			$Text = [string]$InputObject
			if ($Text.Trim() -eq '') {
				return
			}
			foreach ($Piece in $Text.Split(';')) {
				$Trimmed = $Piece.Trim()
				if ($Trimmed) {
					$Parts.Add($Trimmed)
				}
			}
		}

		if ($Parts.Count -eq 0) {
			return
		}

		, [string[]]$Parts.ToArray()
	}
}
