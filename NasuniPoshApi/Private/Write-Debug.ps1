function Write-Debug {
	<#
	.SYNOPSIS
		Module-scoped proxy for Write-Debug that works around the
		PS 5.1 preference variable propagation bug.

	.DESCRIPTION
		On PowerShell 5.1, when any scope in the call chain has
		$DebugPreference = 'Continue', the parameter binder treats
		CmdletBinding functions as if -Debug was explicitly passed.
		The -Debug switch sets $DebugPreference = 'Inquire' inside
		the function, prompting "Continue this operation?" on every
		Write-Debug call.

		This proxy shadows Microsoft.PowerShell.Utility\Write-Debug
		within the module scope. When $script:ModuleDebugMode is
		$true, it forces $DebugPreference = 'Continue' locally
		before calling the real cmdlet, bypassing the bug entirely.
		When debug mode is off, it still overrides 'Inquire' to
		'Continue' since 'Inquire' only appears due to the bug.

		This function deliberately omits [CmdletBinding()] to avoid
		triggering the same bug on itself.
	#>
	param(
		[Parameter(Position = 0)]
		[string]$Message
	)

	if ($script:ModuleDebugMode -or
		$DebugPreference -notin @('SilentlyContinue', 'Ignore')) {
		$DebugPreference = 'Continue'
		Microsoft.PowerShell.Utility\Write-Debug $Message
	}
}
