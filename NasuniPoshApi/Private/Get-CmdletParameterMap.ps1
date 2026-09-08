function Get-CmdletParameterMap {
	<#
	.SYNOPSIS
		Maps lowercase parameter names and aliases to the cmdlet's
		PascalCase parameter names.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[string]$CommandName
	)

	$Skip = @(
		'Verbose', 'Debug', 'ErrorAction', 'WarningAction',
		'InformationAction', 'ErrorVariable', 'WarningVariable',
		'InformationVariable', 'OutVariable', 'OutBuffer',
		'PipelineVariable', 'WhatIf', 'Confirm'
	)

	$Cmd = @(
		Get-Command -Name $CommandName -CommandType Function `
			-ErrorAction Stop
	)[0]
	$Map = @{}
	foreach ($Entry in $Cmd.Parameters.GetEnumerator()) {
		$ParamName = $Entry.Key
		if ($Skip -contains $ParamName) {
			continue
		}
		$Map[$ParamName.ToLowerInvariant()] = $ParamName
		foreach ($Alias in @($Entry.Value.Aliases)) {
			if ($Alias) {
				$Map[$Alias.ToLowerInvariant()] = $ParamName
			}
		}
	}
	$Map
}
