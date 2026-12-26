function Resolve-PowerGuid {
    <#
    .SYNOPSIS
        Resolves a GUID string, a powercfg alias (SCHEME_CURRENT, SUB_SLEEP,
        STANDBYIDLE, ...) or, for schemes and profiles, a name, to a GUID. Throws a
        terminating error in the calling cmdlet when it cannot.
    .EXAMPLE
        $subGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value 'SUB_SLEEP' -Kind Subgroup

        Returns 238c9fa8-0aad-41ed-83f4-97be242c8f20, the sleep subgroup GUID.
    #>
    [CmdletBinding()]
    [OutputType([guid])]
    param(
        # The caller's $PSCmdlet, so the error is attributed to the public function.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        # GUID string, powercfg alias or (for -Kind Scheme and Profile) exact name.
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Value,

        # What the value names. Only Scheme and Profile also match by name; it also picks the error id.
        [Parameter(Mandatory = $true)]
        [ValidateSet('Scheme', 'Subgroup', 'Setting', 'Profile')]
        [string]$Kind
    )

    $r = [PsPowerCfg.Safe]::ResolveGuid($Value)
    if (-not $r.Failed -and $null -ne $r.Value) {
        [guid]$r.Value
        return
    }

    if (-not $r.Failed -and $Kind -eq 'Scheme') {
        $r = [PsPowerCfg.Safe]::GetSchemes()
        $match = @($r.Value | Where-Object -FilterScript { $_.Name -eq $Value })
        if ($match.Count -eq 1) {
            $match[0].Guid
            return
        }
    }

    if (-not $r.Failed -and $Kind -eq 'Profile') {
        $match = @(Get-PowerProfile | Where-Object -FilterScript { $_.Name -eq $Value })
        if ($match.Count -eq 1) {
            $match[0].Guid
            return
        }
    }

    if ($r.Failed) {
        $errorId = "Resolve$($Kind)Failed"
        $Cmdlet.ThrowTerminatingError((New-NativeErrorRecord -Result $r -ErrorId $errorId -TargetObject $Value))
    }

    $exception = [System.ArgumentException]::new(
        "'$Value' is not a $($Kind.ToLowerInvariant()) GUID or a known alias (see Get-PowerAlias).")
    $Cmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
            $exception,
            "Unknown$Kind",
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $Value))
}
