function Get-NasuniDataApiFolderContents {
	<#
	.SYNOPSIS
		Retrieves folder contents from a Nasuni Edge Appliance using the
		Data API.

	.DESCRIPTION
		Lists files and folders within a specified path on a Nasuni Edge
		Appliance (NEA) using the Nasuni Data API (mobileapi). Preferred
		over CIFS/SMB enumeration because it works for volumes not
		accessible via SMB, provides better performance, and does not
		require SMB connectivity.

		Constructs a Data API endpoint URL by combining the share name and
		path, normalizing path separators (backslashes to forward slashes),
		and removing duplicate slashes.

	.PARAMETER Hostname
		DNS name or IP address of the Nasuni Edge Appliance hosting the
		share. Accepts pipeline input by property name.

	.PARAMETER ShareName
		Name of the share to access. The share must be mobile-enabled on
		the NEA. Accepts pipeline input by property name.

	.PARAMETER Path
		Folder path within the share to enumerate. Both "/" and "\" are
		accepted and normalized. Path is relative to the share root.

	.PARAMETER UserName
		Data API username. If omitted you will be prompted. Supply this
		parameter to enable DPAPI-backed credential caching for unattended
		automation.

	.PARAMETER Password
		Data API password. Prefer omitting this parameter so the
		credential-caching system (DPAPI) is used instead of a plain-text
		value.

	.EXAMPLE
		Get-NasuniDataApiFolderContents -Hostname nea.example.com `
			-ShareName share1 -Path "/folder1" -UserName admin

		Lists folder contents for "/folder1" in share "share1".

	.EXAMPLE
		Get-NasuniDataApiFolderContents -Hostname 192.168.1.100 `
			-ShareName Data -Path "\Projects\2024" -UserName admin

		Lists folder contents using backslash delimiters (auto-normalized).

	.OUTPUTS
		PSCustomObject. The Data API response including an items array of
		files and folders with name, type, size, and other properties.

	.NOTES
		Uses Invoke-NasuniRestMethod with Type='DataAPI'. The share must be
		mobile-enabled (mobile=true). API endpoint format:
		https://{Hostname}/mobileapi/1/fs/{ShareName}/{Path}

	.LINK
		Get-NasuniVolumeReport

	.LINK
		Invoke-NasuniRestMethod
	#>
	[CmdletBinding()]
	param (
		[Parameter(Position = 1, Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[string]$Hostname,

		[Parameter(Position = 2, Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[string]$ShareName,

		[Parameter(Position = 3, Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
		[string]$Path,

		[string]$UserName,

		[string]$Password
	)

	begin {
		if (-not $UserName) {
			$UserName = (Get-Password -SavePassword -ApplicationName "NasuniPoshApi").UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString -UserName $UserName
		}
	}

	process {
		try {
			if ($Hostname) { $Hostname = $Hostname.Trim() }

			if (-not (Test-Hostname $Hostname)) {
				$ErrorMessage = Format-ErrorMessage `
					-Action "Get folder listing" `
					-Context @{
						host   = $Hostname
						type   = 'DataAPI'
						reason = $script:ModuleConstants.InvalidHostnameReason
					}
				Write-Error $ErrorMessage
				return
			}

			$CombinedPath = "$ShareName/" + ($Path -replace '\\', '/')
			$CombinedPath = $CombinedPath -replace '//+', '/'
			$CombinedPathEncoded = ConvertTo-EncodedPathSegments -Path $CombinedPath

			$Uri = "https://$Hostname/mobileapi/1/fs/$CombinedPathEncoded"

			Write-Verbose "Get folder listing: share '$ShareName', path '$Path'..."
			Write-Debug (
				"Getting folder listing " +
				"(Share: $ShareName, Path: $Path, " +
				"Hostname: $Hostname)..."
			)

			$RestParams = @{
				Hostname     = $Hostname
				UserName     = $UserName
				Password     = $Password
				Uri          = $Uri
				Method       = 'Get'
				Type         = 'DataAPI'
				ErrorAction  = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams

			Write-Output $Response
		} catch {
			Write-Debug (
				"$($MyInvocation.MyCommand.Name): " +
				"An error has occurred: $($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Get folder listing" `
				-Context @{
					host  = $Hostname
					share = $ShareName
					path  = $Path
					type  = 'DataAPI'
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		}
	}
}
