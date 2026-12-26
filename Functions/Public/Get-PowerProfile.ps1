function Get-PowerProfile {
    <#
    .SYNOPSIS
        Lists the processor power management (PPM) profiles. Equivalent to
        powercfg /listprofiles.
    .DESCRIPTION
        Windows switches between these profiles by itself, for example to LowLatency or
        EcoQos. Each one can override processor settings of a power or overlay scheme.

        There is no public Win32 API for profiles, so this runs powercfg /listprofiles. It
        lists the profiles that have at least one value set. The asterisk that powercfg
        prints after some names is not documented and is left out.
    .EXAMPLE
        Get-PowerProfile

        Lists every profile with its name, alias and GUID.
    .OUTPUTS
        PsPowerCfg.PowerProfile
    #>
    [CmdletBinding()]
    [OutputType('PsPowerCfg.PowerProfile')]
    param(
        # Filter by profile name or alias. Wildcards are supported.
        [Parameter(Position = 0)]
        [SupportsWildcards()]
        [string]$Name = '*'
    )

    $ignoreCase = [System.Management.Automation.WildcardOptions]::IgnoreCase
    $pattern = [System.Management.Automation.WildcardPattern]::new($Name, $ignoreCase)
    $text = Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList '/listprofiles'
    foreach ($line in ($text -split '\r?\n')) {
        if ($line -notmatch '^\S.*([0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})\s+\((.*)\)') { continue }
        $guid = [guid]$Matches[1]
        $friendly = $Matches[2]
        $alias = [PsPowerCfg.PowerApi]::GetAliasName($guid)
        if (-not ($pattern.IsMatch($friendly) -or ($alias -and $pattern.IsMatch($alias)))) { continue }
        [pscustomobject]@{
            PSTypeName = 'PsPowerCfg.PowerProfile'
            Name       = $friendly
            Alias      = $alias
            Guid       = $guid
        }
    }
}
