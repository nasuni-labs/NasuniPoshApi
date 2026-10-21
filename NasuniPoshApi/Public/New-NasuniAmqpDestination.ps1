function New-NasuniAmqpDestination {
	<#
	.SYNOPSIS
		Creates an AMQP audit destination on an Edge Appliance.

	.DESCRIPTION
		Registers a broker that receives audit events. Available
		on Edge Appliance 8.5 and later. The broker password and
		certificate are sent to the NMC and are not returned.
	.PARAMETER FilerSerialNumber
		Edge Appliance that owns the destination.

	.PARAMETER Name
		Destination name.

	.PARAMETER AmqpHostname
		Broker host. This is not the NMC host.

	.PARAMETER Port
		Broker SSL port.

	.PARAMETER CaCert
		CA certificate, or the server certificate when it is
		self-signed. The value is not written to output.

	.PARAMETER AmqpUserName
		Broker user name. This is not the NMC user.

	.PARAMETER AmqpPassword
		Broker password. Pass it on each call. It is not
		saved in the credential cache. The value is not
		written to output.

	.PARAMETER VHost
		Virtual host on the broker.

	.PARAMETER Headers
		Header pairs added to each audit message. A hashtable
		or an object. Omit it to send an empty object. The list
		command returns headers as an object, and that object
		binds here.

	.PARAMETER Exchange
		Broker exchange. Omit it to leave the field unset.

	.PARAMETER RoutingKey
		Routing key. Omit it to leave the field unset.

	.PARAMETER Verify
		Waits until the appliance reports the change. Without it,
		the command returns when the NMC accepts the request.

	.PARAMETER VerifyTimeoutSeconds
		Seconds to wait when -Verify or -PassThru is set.
		The default is 600.

	.PARAMETER PassThru
		Waits for the appliance, then returns $true.

	.EXAMPLE
		New-NasuniAmqpDestination -NmcHostname nmc.example.com `
			-UserName admin -FilerSerialNumber $Serial `
			-Name audit -AmqpHostname broker.example.com -Port 5671 `
			-CaCert $Cert -AmqpUserName audit -AmqpPassword $Secret `
			-VHost / -Headers @{ source = 'nasuni' } -Verify

		Creates the destination and waits for the appliance.

	.EXAMPLE
		Get-NasuniVolumeConnection -NmcHostname nmc.example.com `
			-UserName admin -VolumeGuid $VolumeGuid |
			Select-Object -First 1 |
			New-NasuniAmqpDestination -NmcHostname nmc.example.com `
				-UserName admin -Name audit `
				-AmqpHostname broker.example.com -Port 5671 `
				-CaCert $Cert -AmqpUserName audit `
				-AmqpPassword $Secret -VHost / -Verify

		Creates the destination on the first appliance connected
		to that volume. The appliance serial comes from the
		pipeline. That object has no headers, so the create
		sends an empty header object.

	.OUTPUTS

		None, or $true when -PassThru is set.

	.LINK

		Get-NasuniAmqpDestination
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Position = 1)]
		[string]$UserName,

		[Parameter(Position = 2)]
		[string]$Password,

		[Parameter(Position = 3, Mandatory = $true)]
		[string]$NmcHostname,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('filer_serial_number')]
		[string]$FilerSerialNumber,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[string]$Name,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('hostname')]
		[string]$AmqpHostname,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[int]$Port,

		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[Alias('ca_cert')]
		[string]$CaCert,

		# No username or password alias. Those names are the
		# NMC sign-in parameters on this command.
		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[string]$AmqpUserName,

		# Review: [string] is required. The NMC JSON body
		# carries this password as text. The value is
		# cleared after the request is sent. It is not
		# stored in the DPAPI cache. That cache holds the
		# console sign-in.
		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[string]$AmqpPassword,

		# No vhost alias. It matches this parameter name, and
		# PowerShell 5.1 then rejects every call that sets it.
		[Parameter(Mandatory = $true,
			ValueFromPipelineByPropertyName = $true)]
		[string]$VHost,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[object]$Headers,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[string]$Exchange,

		[Parameter(ValueFromPipelineByPropertyName = $true)]
		[Alias('routing_key')]
		[string]$RoutingKey,

		[switch]$Verify,

		[int]$VerifyTimeoutSeconds = 600,

		[switch]$PassThru
	)

	begin {
		if (-not $UserName) {
			$Saved = Get-Password -SavePassword `
				-ApplicationName "NasuniPoshApi"
			$UserName = $Saved.UserName
		}
		if (-not $Password -and $UserName) {
			$Password = Resolve-PasswordString `
				-UserName $UserName
		}
	}

	process {
		$BodyObject = $null
		$Body = $null
		$RestParams = $null
		try {
			# The appliance serial is already in the URL. The NMC
			# rejects filer_serial_number in this body as read-only.
			# A listed destination returns headers as an object.
			# ConvertTo-Json writes that the same way as a hashtable.
			# A string would become a JSON string, so reject it.
			if ($null -eq $Headers) {
				$Headers = @{}
			}
			$HeadersOk = ($Headers -is [System.Collections.IDictionary]) -or
				($Headers -is [System.Management.Automation.PSCustomObject])
			if (-not $HeadersOk) {
				throw (
					"Headers must be a hashtable or an object " +
					"with properties."
				)
			}
			$BodyObject = @{
				name      = $Name
				hostname  = $AmqpHostname
				port      = $Port
				ca_cert   = $CaCert
				username  = $AmqpUserName
				password  = $AmqpPassword
				vhost     = $VHost
				headers   = $Headers
			}
			if ($Exchange) { $BodyObject['exchange'] = $Exchange }
			if ($RoutingKey) { $BodyObject['routing_key'] = $RoutingKey }
			$Body = ConvertTo-Json -InputObject $BodyObject -Depth 6
			if (-not $PSCmdlet.ShouldProcess(
				"AMQP destination $Name on NEA $FilerSerialNumber",
				'Create')) {
				return
			}
			$Uri = "https://$NmcHostname/api/" +
				"$($script:ModuleConstants.NmcApiVersion)/filers/" +
				"$FilerSerialNumber/amqp-audit-destinations/"
			$RestParams = @{
				Hostname    = $NmcHostname
				UserName    = $UserName
				Password    = $Password
				Uri         = $Uri
				Method      = 'Post'
				Body        = $Body
				ErrorAction = 'Stop'
			}
			$Response = Invoke-NasuniRestMethod @RestParams
			$RestParams = $null
			$BodyObject = $null
			$Body = $null
			$AmqpPassword = $null
			if ($Verify -or $PassThru) {
				$WaitParams = @{
					Response         = $Response
					NmcHostname      = $NmcHostname
					UserName         = $UserName
					Password         = $Password
					Action           = "Create AMQP destination"
					TimeoutSeconds   = $VerifyTimeoutSeconds
					WarnAfterSeconds = 30
					InitialDelayMs   = 1025
					FunctionName     = $MyInvocation.MyCommand.Name
				}
				$SyncResult = Wait-ApiResult @WaitParams
				if ($PassThru -and $SyncResult) {
					Write-Output $true
				}
			}
		} catch {
			Write-Debug (
			"$($MyInvocation.MyCommand.Name): " +
			"An error has occurred: " +
			"$($_.Exception.Message)"
			)
			$ErrorMessage = Format-ErrorMessage `
				-Action "Create AMQP destination" `
				-Context @{
					nmc = $NmcHostname
					filer = $FilerSerialNumber
				} `
				-Exception $_
			Write-Error $ErrorMessage
			return
		} finally {
			$RestParams = $null
			$BodyObject = $null
			$Body = $null
			$AmqpPassword = $null
		}
	}
}
