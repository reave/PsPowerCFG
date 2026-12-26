function Get-PowerProfileSetting {
    <#
    .SYNOPSIS
        Gets the processor settings that a PPM profile sets in a scheme. Equivalent to
        powercfg /queryprofile.
    .DESCRIPTION
        Runs powercfg /queryprofile, because there is no public Win32 API for profiles.
        Only values that the profile sets are returned. Nothing is returned when it sets
        none. A value that is set for AC but not DC, or the other way around, is $null.
    .EXAMPLE
        Get-PowerProfileSetting -PpmProfile PROFILE_ECO

        Lists the processor settings that the EcoQos profile sets in the active scheme.
    .EXAMPLE
        Get-PowerProfile | Get-PowerProfileSetting -Setting PERFEPP

        Shows the energy performance preference of every profile in the active scheme.
    .OUTPUTS
        PsPowerCfg.PowerProfileSetting
    #>
    [CmdletBinding()]
    [OutputType('PsPowerCfg.PowerProfileSetting')]
    param(
        # Profile GUID, alias or name. Accepts Guid from Get-PowerProfile.
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('Guid', 'ProfileGuid')]
        [string]$PpmProfile,

        # Limit to one processor setting.
        [Parameter(Position = 1)]
        [string]$Setting,

        # Power or overlay scheme: GUID, alias or name. Default: the active scheme.
        [string]$Scheme = 'SCHEME_CURRENT'
    )

    process {
        $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
        $profileGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $PpmProfile -Kind Profile
        # Reading the name fails for a scheme that does not exist. powercfg.exe fails the same
        # way for that and for a profile that sets nothing, so check first.
        $schemeName = [PsPowerCfg.Safe]::ReadFriendlyName($schemeGuid, $null, $null)
        if ($null -eq $schemeName) {
            $exception = [System.Management.Automation.ItemNotFoundException]::new(
                "Power scheme $schemeGuid was not found.")
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'PowerSchemeNotFound',
                    [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                    $schemeGuid))
            return
        }
        $arguments = @('/queryprofile', "$schemeGuid", "$profileGuid")
        if ($Setting) {
            $arguments += "$(Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Setting -Kind Setting)"
        }
        $text = Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList $arguments -IgnoreExitCode
        foreach ($entry in ConvertFrom-PowerCfgQuery -Text $text) {
            if ($null -eq $entry.AcValue -and $null -eq $entry.DcValue) { continue }
            [pscustomobject]@{
                PSTypeName   = 'PsPowerCfg.PowerProfileSetting'
                SchemeGuid   = $schemeGuid
                ProfileGuid  = $profileGuid
                ProfileAlias = [PsPowerCfg.PowerApi]::GetAliasName($profileGuid)
                Guid         = $entry.Setting
                Name         = [PsPowerCfg.Safe]::ReadFriendlyName(
                    $null, $script:ProcessorSubgroup, $entry.Setting)
                Alias        = [PsPowerCfg.PowerApi]::GetAliasName($entry.Setting)
                AcValue      = $entry.AcValue
                DcValue      = $entry.DcValue
            }
        }
    }
}
