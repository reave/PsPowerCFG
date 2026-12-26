function Compare-PowerScheme {
    <#
    .SYNOPSIS
        Lists the settings that differ between a scheme and another scheme or a baseline file.
    .DESCRIPTION
        Compares the AC and DC values of every setting, hidden ones included, and returns
        only the differences. No output means there is no drift.

        Status is Different, or says where a setting is missing: MissingInDifference or
        MissingInReference. A setting is missing when the computer does not have it, for
        example because of another Windows version or driver.
    .EXAMPLE
        Compare-PowerScheme -BaselinePath .\baseline.json

        Lists what changed in the active scheme since Export-PowerBaseline wrote the file.
    .EXAMPLE
        Compare-PowerScheme -ReferenceScheme SCHEME_BALANCED -DifferenceScheme SCHEME_MIN

        Lists the settings in which High performance differs from Balanced.
    .OUTPUTS
        PsPowerCfg.PowerSchemeDifference
    #>
    [CmdletBinding(DefaultParameterSetName = 'Scheme')]
    [OutputType('PsPowerCfg.PowerSchemeDifference')]
    param(
        # The expected values: scheme GUID, alias or name.
        [Parameter(ParameterSetName = 'Scheme', Mandatory = $true, Position = 0)]
        [string]$ReferenceScheme,

        # The expected values: a file written by Export-PowerBaseline.
        [Parameter(ParameterSetName = 'Baseline', Mandatory = $true)]
        [string]$BaselinePath,

        # The scheme to check. Default: the active scheme.
        [Parameter(Position = 1)]
        [string]$DifferenceScheme = 'SCHEME_CURRENT'
    )

    if ($PSCmdlet.ParameterSetName -eq 'Baseline') {
        $reference = @(Read-PowerBaseline -Cmdlet $PSCmdlet -Path $BaselinePath)
    } else {
        $referenceGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $ReferenceScheme -Kind Scheme
        $reference = @(Get-PowerSetting -Scheme $referenceGuid -IncludeHidden)
    }
    $differenceGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $DifferenceScheme -Kind Scheme
    $remaining = [ordered]@{}
    foreach ($s in Get-PowerSetting -Scheme $differenceGuid -IncludeHidden) {
        $remaining["$($s.SubgroupGuid)/$($s.Guid)"] = $s
    }

    $pairs = @(
        foreach ($s in $reference) {
            $key = "$($s.SubgroupGuid)/$($s.Guid)"
            , @($s, $remaining[$key])
            $remaining.Remove($key)
        }
        foreach ($s in $remaining.Values) { , @($null, $s) }
    )
    foreach ($pair in $pairs) {
        $ref, $dif = $pair
        $status = 'Different'
        if (-not $dif) {
            $status = 'MissingInDifference'
        } elseif (-not $ref) {
            $status = 'MissingInReference'
        } elseif ($ref.AcValue -eq $dif.AcValue -and $ref.DcValue -eq $dif.DcValue) {
            continue
        }
        $either = if ($dif) { $dif } else { $ref }
        [pscustomobject]@{
            PSTypeName        = 'PsPowerCfg.PowerSchemeDifference'
            Status            = $status
            SchemeGuid        = $differenceGuid
            SubgroupGuid      = $either.SubgroupGuid
            Guid              = $either.Guid
            Name              = $either.Name
            Alias             = $either.Alias
            ReferenceAcValue  = if ($ref) { $ref.AcValue } else { $null }
            DifferenceAcValue = if ($dif) { $dif.AcValue } else { $null }
            ReferenceDcValue  = if ($ref) { $ref.DcValue } else { $null }
            DifferenceDcValue = if ($dif) { $dif.DcValue } else { $null }
        }
    }
}
