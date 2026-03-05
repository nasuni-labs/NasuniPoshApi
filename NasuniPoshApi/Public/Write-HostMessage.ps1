function Write-HostMessage {
	<#
	.SYNOPSIS
		Writes a message to the console via Write-Information
		or Write-Host depending on PowerShell version.

	.DESCRIPTION
		Version-aware helper that displays a message to the user.
		On PowerShell 5.0+, uses Write-Information with a
		HostInformationMessage for colored output that is also
		captured in the information stream. On PowerShell 4.0,
		falls back to Write-Host.

		By default, forces -InformationAction Continue so messages
		are always visible (matching Write-Host behavior). Use
		-NoForce to defer to $InformationPreference instead.

		When called from within the NasuniPoshApi module,
		automatically adds 'NasuniPoshApi' to the Tags
		array on PS 5.0+ if not already present. External
		callers do not receive the module tag automatically.

	.PARAMETER Message
		The text to display.

	.PARAMETER ForegroundColor
		Optional console foreground color.

	.PARAMETER BackgroundColor
		Optional console background color. Defaults to the
		current host background color.

	.PARAMETER Tags
		Optional string array of tags for Write-Information.
		'NasuniPoshApi' is added automatically when the
		caller is inside the module. Ignored on PowerShell 4.0.

	.PARAMETER NoForce
		When specified, does not force -InformationAction Continue
		on Write-Information. Instead, defers to the caller's
		$InformationPreference or -InformationAction common
		parameter. Ignored on PowerShell 4.0.

	.EXAMPLE
		Write-HostMessage "Processing volume..."

	.EXAMPLE
		Write-HostMessage "Trace output" -ForegroundColor DarkCyan `
			-Tags 'NasuniPoshApiTrace'

	.EXAMPLE
		Write-HostMessage "Optional detail" -NoForce

	.OUTPUTS
		None. Writes to the information or host stream.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 0, Mandatory = $true)]
		[string]$Message,

		[System.ConsoleColor]$ForegroundColor,

		[System.ConsoleColor]$BackgroundColor,

		[string[]]$Tags,

		[switch]$NoForce
	)

	if ($PSVersionTable.PSVersion.Major -ge 5) {
		$InfoMessage = [System.Management.Automation.HostInformationMessage]@{
			Message = $Message
		}

		if ($PSBoundParameters.ContainsKey('ForegroundColor')) {
			$InfoMessage.ForegroundColor = $ForegroundColor
		}

		if ($PSBoundParameters.ContainsKey('BackgroundColor')) {
			$InfoMessage.BackgroundColor = $BackgroundColor
		} else {
			$InfoMessage.BackgroundColor = $Host.UI.RawUI.BackgroundColor
		}

		$EffectiveTags = if ($Tags) { [string[]]@($Tags) } else { @() }

		if ('NasuniPoshApi' -notin $EffectiveTags) {
			$CallerModuleName = try {
				(Get-PSCallStack)[1].InvocationInfo.MyCommand.ModuleName
			} catch { $null }

			if ($CallerModuleName -eq 'NasuniPoshApi') {
				$EffectiveTags += 'NasuniPoshApi'
			}
		}

		$WriteInfoParams = @{
			MessageData = $InfoMessage
			Tags        = $EffectiveTags
		}

		if (-not $NoForce) {
			$WriteInfoParams['InformationAction'] = 'Continue'
		}

		Write-Information @WriteInfoParams
	} else {
		$HostParams = @{}

		if ($PSBoundParameters.ContainsKey('ForegroundColor')) {
			$HostParams['ForegroundColor'] = $ForegroundColor
		}

		if ($PSBoundParameters.ContainsKey('BackgroundColor')) {
			$HostParams['BackgroundColor'] = $BackgroundColor
		}

		Write-Host $Message @HostParams
	}
}
