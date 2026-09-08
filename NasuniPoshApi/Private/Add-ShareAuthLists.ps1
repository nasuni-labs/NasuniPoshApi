function Add-ShareAuthLists {
	<#
	.SYNOPSIS
		Adds converted ACL list entries to an auth hashtable.

	.DESCRIPTION
		Converts each bound list with ConvertFrom-DelimitedList.
		Blank values are omitted. The whole cell #CLEAR becomes an
		empty array. Returns $true when at least one list was present
		after conversion so callers can default authall to false.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[hashtable]$Auth,

		[Parameter(Mandatory = $true)]
		[hashtable]$Lists
	)

	$HasListAuth = $false
	foreach ($Key in @($Lists.Keys)) {
		$SplitList = ConvertFrom-DelimitedList $Lists[$Key]
		if ($null -ne $SplitList) {
			$Auth[$Key] = $SplitList
			$HasListAuth = $true
		}
	}
	return $HasListAuth
}
