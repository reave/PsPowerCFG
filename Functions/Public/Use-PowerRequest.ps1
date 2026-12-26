function Use-PowerRequest {
    <#
    .SYNOPSIS
        Keeps the computer or the display on while a script block runs.
    .DESCRIPTION
        Holds a power request (PowerCreateRequest, PowerSetRequest) for as long as the
        script block runs. The request ends when the script block finishes, fails or is
        stopped with Ctrl+C, and when the PowerShell process ends. powercfg /requests and
        Get-PowerRequest show it with its reason. Does not need elevation.

        A request stops the idle timeout only. It does not stop a user from choosing Sleep
        or closing the lid, and on battery Windows can end it early on computers with
        Modern Standby.
    .EXAMPLE
        Use-PowerRequest -Reason 'Nightly backup' -ScriptBlock { .\Backup.ps1 }

        Runs the backup without letting the computer go to sleep when idle. The output of
        the script is returned.
    .EXAMPLE
        Use-PowerRequest -Type System, Display -Reason 'Dashboard' -ScriptBlock { .\Show-Dashboard.ps1 }

        Also keeps the display on.
    #>
    [CmdletBinding()]
    param(
        # What to run. It runs in the caller's scope, like the call operator (&).
        [Parameter(Mandatory = $true, Position = 0)]
        [scriptblock]$ScriptBlock,

        # The reason that powercfg /requests shows.
        [ValidateNotNullOrEmpty()]
        [string]$Reason = 'PowerShell script',

        # System keeps the computer on. Display keeps the display on. Execution keeps the
        # process running on computers with Modern Standby. AwayMode makes sleep only turn
        # off display and sound, on computers that support it.
        [PsPowerCfg.PowerRequestType[]]$Type = [PsPowerCfg.PowerRequestType]::System
    )

    $r = [PsPowerCfg.Safe]::CreateRequest($Reason, $Type)
    if ($r.Failed) {
        $PSCmdlet.ThrowTerminatingError((New-NativeErrorRecord -Result $r -ErrorId 'UsePowerRequestFailed'))
    }
    try {
        & $ScriptBlock
    } finally {
        $r.Value.Dispose()
    }
}
