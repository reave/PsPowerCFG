function Update-ActivePowerScheme {
    <#
    .SYNOPSIS
        Applies the active scheme again, so that values powercfg.exe wrote take effect.
    .EXAMPLE
        Update-ActivePowerScheme -Cmdlet $PSCmdlet

        Activates the scheme that is already active.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Private. The callers ask before they write.')]
    [CmdletBinding()]
    param(
        # The caller's $PSCmdlet, so errors are attributed to the public function.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet]$Cmdlet
    )

    $r = [PsPowerCfg.Safe]::GetActiveScheme()
    if (-not $r.Failed) { $r = [PsPowerCfg.Safe]::SetActiveScheme($r.Value) }
    if ($r.Failed) { $Cmdlet.WriteError((New-NativeErrorRecord -Result $r -ErrorId 'SetActivePowerSchemeFailed')) }
}
