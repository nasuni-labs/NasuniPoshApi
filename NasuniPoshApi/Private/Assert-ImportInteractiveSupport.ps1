function Assert-ImportInteractiveSupport {
	<#
	.SYNOPSIS
		Stops Interactive import when Out-GridView is not available.

	.DESCRIPTION
		-Interactive requires Out-GridView in a Windows desktop session.
		Call this before piping rows to Out-GridView. When the cmdlet is
		missing, throw a terminating error with reason and next steps.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[System.Management.Automation.PSCmdlet]$Cmdlet
	)

	if (Get-Command -Name Out-GridView -ErrorAction SilentlyContinue) {
		return
	}

	$Message = (
		'-Interactive requires the Out-GridView cmdlet in an interactive ' +
		'Windows desktop PowerShell session. Out-GridView was not found ' +
		'in this session. Re-run without -Interactive to import all ' +
		'classified rows, or run from Windows PowerShell 5.1 or PowerShell ' +
		'7 on Windows Desktop (not Server Core, Nano Server, or a ' +
		'headless session). If you are already on Windows desktop ' +
		'PowerShell 7 and Out-GridView is still missing, install a current ' +
		'PowerShell 7 for Windows, or install ' +
		'Microsoft.PowerShell.GraphicalTools from the PowerShell Gallery.'
	)

	$Exception = New-Object System.InvalidOperationException($Message)
	$ErrorRecord = New-Object System.Management.Automation.ErrorRecord(
		$Exception,
		'InteractiveRequiresOutGridView',
		[System.Management.Automation.ErrorCategory]::NotInstalled,
		'Out-GridView'
	)
	$Cmdlet.ThrowTerminatingError($ErrorRecord)
}
