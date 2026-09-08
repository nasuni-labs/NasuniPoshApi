function Resolve-SecOptions {
	<#
	.SYNOPSIS
		Splits and validates NFS sec_options for New/Set and Import.

	.DESCRIPTION
		Accepts a scalar, semicolon-delimited CSV cell, or string array
		(as written by ConvertTo-FlatExportObject on export). Splits
		with ConvertFrom-DelimitedList, then checks each value against
		sys, krb5, krb5i, and krb5p. Blank input returns nothing so
		the caller can omit the field. #CLEAR returns an empty array.
	#>
	[CmdletBinding()]
	param (
		[Parameter()]
		[AllowNull()]
		[AllowEmptyString()]
		[AllowEmptyCollection()]
		$InputObject,

		[Parameter()]
		[System.Management.Automation.PSCmdlet]$Cmdlet,

		[Parameter()]
		[switch]$Required
	)

	$Allowed = @('sys', 'krb5', 'krb5i', 'krb5p')
	$Split = ConvertFrom-DelimitedList $InputObject

	if ($null -eq $Split) {
		if ($Required) {
			$Message = (
				'SecOptions cannot be blank. Use one or more of: ' +
				'sys, krb5, krb5i, krb5p (semicolon-separated in CSV).'
			)
			$Exception = New-Object System.ArgumentException($Message)
			$ErrorRecord = New-Object System.Management.Automation.ErrorRecord(
				$Exception,
				'SecOptionsBlank',
				[System.Management.Automation.ErrorCategory]::InvalidArgument,
				$InputObject
			)
			if ($Cmdlet) {
				$Cmdlet.ThrowTerminatingError($ErrorRecord)
			}
			throw $ErrorRecord
		}
		return
	}

	$List = @($Split)
	# #CLEAR becomes an empty array, not $null. Create (-Required)
	# still needs one or more protocols.
	if ($Required -and $List.Count -eq 0) {
		$Message = (
			'SecOptions cannot be blank. Use one or more of: ' +
			'sys, krb5, krb5i, krb5p (semicolon-separated in CSV).'
		)
		$Exception = New-Object System.ArgumentException($Message)
		$ErrorRecord = New-Object System.Management.Automation.ErrorRecord(
			$Exception,
			'SecOptionsBlank',
			[System.Management.Automation.ErrorCategory]::InvalidArgument,
			$InputObject
		)
		if ($Cmdlet) {
			$Cmdlet.ThrowTerminatingError($ErrorRecord)
		}
		throw $ErrorRecord
	}
	foreach ($Item in $List) {
		if ($Allowed -notcontains $Item) {
			$Message = (
				"Invalid sec_options value '$Item'. Allowed values: " +
				'sys, krb5, krb5i, krb5p.'
			)
			$Exception = New-Object System.ArgumentException($Message)
			$ErrorRecord = New-Object System.Management.Automation.ErrorRecord(
				$Exception,
				'SecOptionsInvalid',
				[System.Management.Automation.ErrorCategory]::InvalidArgument,
				$Item
			)
			if ($Cmdlet) {
				$Cmdlet.ThrowTerminatingError($ErrorRecord)
			}
			throw $ErrorRecord
		}
	}

	Write-Output (, ([string[]]$List))
}
