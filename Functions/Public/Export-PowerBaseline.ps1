function Export-PowerBaseline {
    <#
    .SYNOPSIS
        Saves the AC and DC values of every setting in a scheme to a JSON file.
    .DESCRIPTION
        The file is readable, works in source control and can be compared or applied on
        another computer with Compare-PowerScheme and Import-PowerBaseline. It holds values
        only. Use Export-PowerScheme to move a whole scheme.

        Hidden settings are included. Does not need elevation.
    .EXAMPLE
        Export-PowerBaseline -Path .\baseline.json

        Saves the active scheme and returns the file.
    .OUTPUTS
        System.IO.FileInfo
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.IO.FileInfo])]
    param(
        # Destination file. An existing file is replaced.
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Path,

        # Scheme GUID, alias or name. Default: the active scheme.
        [string]$Scheme = 'SCHEME_CURRENT'
    )

    $schemeGuid = Resolve-PowerGuid -Cmdlet $PSCmdlet -Value $Scheme -Kind Scheme
    # Stop: a baseline without the settings that could not be read would look complete.
    $all = @(Get-PowerSetting -Scheme $schemeGuid -IncludeHidden -ErrorAction Stop)
    $baseline = [ordered]@{
        FormatVersion = 1
        SchemeGuid    = "$schemeGuid"
        SchemeName    = [PsPowerCfg.Safe]::ReadFriendlyName($schemeGuid, $null, $null)
        Settings      = @(foreach ($s in $all) {
                [ordered]@{
                    SubgroupGuid = "$($s.SubgroupGuid)"
                    Guid         = "$($s.Guid)"
                    Name         = $s.Name
                    Alias        = $s.Alias
                    AcValue      = $s.AcValue
                    DcValue      = $s.DcValue
                }
            })
    }
    $full = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not $PSCmdlet.ShouldProcess($full, "Save $($all.Count) settings of scheme $schemeGuid")) { return }
    $target = Resolve-OutputPath -Cmdlet $PSCmdlet -Path $Path
    # WriteAllText writes UTF-8 without a byte order mark in both editions.
    [System.IO.File]::WriteAllText($target, ($baseline | ConvertTo-Json -Depth 4))
    [System.IO.FileInfo]::new($target)
}
