function Get-UniqueServerDescriptions {
	<#
	.SYNOPSIS
		Returns a comma-separated list of unique Nasuni Edge Appliance (NEA) descriptions
		for a set of volume-NEA server items.

	.DESCRIPTION
		Deduplicates servers by NEA serial number and resolves each
		unique serial to its NEA description via the supplied lookup
		table. Returns the descriptions joined with ", ".

	.PARAMETER Servers
		List of CalcVolInfo-style objects whose VolInfo.filer_serial_number
		property identifies the NEA.

	.PARAMETER FilerLookup
		Hashtable mapping NEA serial numbers to NEA objects (each
		having a .description property).

	.OUTPUTS
		String. Comma-separated NEA descriptions, or empty string
		if no valid NEAs are found.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[AllowEmptyCollection()]
		[System.Collections.Generic.List[PSCustomObject]]$Servers,

		[Parameter(Mandatory = $true)]
		[hashtable]$FilerLookup
	)

	# HashSet.Add() returns $true only for new entries, so this
	# single call both deduplicates serials and gates the lookup.
	$Serials = New-Object 'System.Collections.Generic.HashSet[string]'
	$Descriptions = New-Object System.Collections.Generic.List[string]

	foreach ($Server in $Servers) {
		$Serial = $Server.VolInfo.filer_serial_number
		if ($Serials.Add($Serial) -and $FilerLookup.ContainsKey($Serial)) {
			$null = $Descriptions.Add($FilerLookup[$Serial].description)
		}
	}

	return ($Descriptions -join ", ")
}
