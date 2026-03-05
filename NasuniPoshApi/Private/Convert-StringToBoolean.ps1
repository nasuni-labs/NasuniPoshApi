function Convert-StringToBoolean {
	[CmdletBinding(DefaultParameterSetName = 'NoAllowBlank')]
	param (
		[Parameter(
			Position = 0,
			ValueFromPipeline = $true,
			Mandatory = $true
		)]
		[AllowEmptyString()]
		[string]$String,

		[switch]$ReturnNullOnFailure,

		[Parameter(ParameterSetName = 'AllowBlank')]
		[switch]$AllowBlank,

		[Parameter(ParameterSetName = 'AllowBlank')]
		[bool]$ValueIfBlank = $false
	)

	switch -Regex ($String) {
		# Matches: yes, y, 1, true, t (case-insensitive)
		'\Ayes\Z|\Ay\Z|\A1\Z|\Atrue\Z|\At\Z' {
			return $true
		}

		# Matches: no, n, 0, false, f (case-insensitive)
		'\Ano\Z|\An\Z|\A0\Z|\Afalse\Z|\Af\Z' {
			return $false
		}

		# Matches blank: empty string or whitespace-only
		'^\s*$' {
			if ($AllowBlank.IsPresent) {
				return $ValueIfBlank
			} else {
				# Return the original value if it could not be validated.
				return $String
			}
		}

		default {
			if ($ReturnNullOnFailure.IsPresent) {
				return $null
			} else {
				# Return the original value if it could not be validated.
				return $String
			}
		}
	}
}
