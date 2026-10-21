function New-EncryptionKeyForm {
	<#
	.SYNOPSIS
		Builds the multipart body for an encryption-key upload.

	.DESCRIPTION
		Places the key text in a file part named key_file.
		Adds a passphrase part only when one is supplied.
		Returns the form text and the matching content type.
	.PARAMETER KeyFile
		GPG key file contents.

	.PARAMETER Passphrase
		Passphrase for the key file, when the file has one.

	.OUTPUTS
		PSCustomObject with Body and ContentType.
	#>
	[CmdletBinding()]
	param (
		[Parameter(Mandatory = $true)]
		[AllowEmptyString()]
		[string]$KeyFile,

		[string]$Passphrase
	)

	# This NMC rejects application/json for this upload
	# (HTTP 415). The key text is a multipart file part.
	$Boundary = 'NasuniBoundary' +
		[guid]::NewGuid().ToString('N')
	$FileLines = @(
		"--$Boundary"
		'Content-Disposition: form-data; name="key_file"; filename="key.gpg"'
		'Content-Type: application/octet-stream'
		''
		$KeyFile
	)
	$Body = ($FileLines -join "`r`n") + "`r`n"
	if ($Passphrase) {
		$PassLines = @(
			"--$Boundary"
			'Content-Disposition: form-data; name="passphrase"'
			''
			$Passphrase
		)
		$Body += ($PassLines -join "`r`n") + "`r`n"
	}
	$Body += "--$Boundary--`r`n"
	$ContentType = 'multipart/form-data; boundary=' + $Boundary

	$Form = New-Object PSObject
	$Form | Add-Member -NotePropertyName Body -NotePropertyValue $Body
	$Form | Add-Member -NotePropertyName ContentType `
		-NotePropertyValue $ContentType
	return $Form
}
