function Set-CertificatePolicy {
	<#
	.SYNOPSIS
		Configures a permissive certificate validation policy for self-signed certificates.
	#>

	[CmdletBinding()]
	param()

	# PS 6+ (Core): Certificate bypass is handled per-request
	# via -SkipCertificateCheck on Invoke-RestMethod.
	# PS 4.0/5.1 (Desktop): Use TrustAllCertsPolicy to bypass
	# certificate validation globally.
	if ($PSVersionTable.PSVersion.Major -ge 6) {
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"PS Core detected -- certificate bypass " +
			"handled per-request via -SkipCertificateCheck."
		)
	} else {
		# C# types persist for the process lifetime, surviving
		# module re-imports -- only add if not already present
		if (-not ("TrustAllCertsPolicy" -as [type])) {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"Adding TrustAllCertsPolicy type definition."
			)
			Add-Type -TypeDefinition @"
	    using System.Net;
	    using System.Security.Cryptography.X509Certificates;
	    public class TrustAllCertsPolicy : ICertificatePolicy {
	        public bool CheckValidationResult(
	            ServicePoint srvPoint, X509Certificate certificate,
	            WebRequest request, int certificateProblem) {
	            return true;
	        }
	    }
"@
		} else {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"TrustAllCertsPolicy type already exists."
			)
		}

		# Always set the policy -- it may have been cleared by
		# a module re-import or another script
		[System.Net.ServicePointManager]::CertificatePolicy =
			New-Object -TypeName TrustAllCertsPolicy
		Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"CertificatePolicy set to TrustAllCertsPolicy."
		)
	}
}
