function Export-PowerScheme {
    <#
    .SYNOPSIS
        Exports a power scheme to a .pow file. Equivalent to powercfg /export.
    .DESCRIPTION
        Windows has no public API that writes the .pow format (PowerImportPowerScheme
        exists, an export counterpart does not), so this runs powercfg.exe /export
        with output captured in memory and the exit code checked. The file can be
        re-imported with Import-PowerScheme or powercfg /import. Requires an
        elevated session (powercfg /export fails with 0x522 otherwise).
    .EXAMPLE
        Get-ActivePowerScheme | Export-PowerScheme -Path C:\Temp\active.pow

        Saves the active scheme to C:\Temp\active.pow and returns the file.
    .OUTPUTS
        System.IO.FileInfo
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.IO.FileInfo])]
    param(
        # Scheme GUID. Accepts pipeline input from Get-PowerScheme.
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true,
            ValueFromPipelineByPropertyName = $true)]
        [Alias('ID', 'SchemeGuid')]
        [guid]$Guid,

        # Destination file, for one scheme. Relative paths resolve against the current
        # PowerShell location. Default: .\<scheme name>.pow, or .\<scheme name>-<GUID>.pow
        # when this call already wrote a scheme with the same name.
        [Parameter(Position = 1)]
        [string]$Path
    )

    begin {
        Assert-IsAdmin -Cmdlet $PSCmdlet
        # Dictionary, not HashSet: Windows PowerShell 5.1 may not have System.Core loaded.
        $ignoreCase = [System.StringComparer]::OrdinalIgnoreCase
        $written = [System.Collections.Generic.Dictionary[string, guid]]::new($ignoreCase)
    }

    process {
        # Not assigned back to $Path: a parameter keeps its value for the next pipeline
        # object, which would send every scheme to the first one's file.
        $file = $Path
        if (-not $file) {
            $name = [PsPowerCfg.Safe]::ReadFriendlyName($Guid, $null, $null)
            if (-not $name) { $name = "$Guid" }
            foreach ($c in [System.IO.Path]::GetInvalidFileNameChars()) { $name = $name.Replace($c, '_') }
            $file = "$name.pow"
        }
        $target = Resolve-OutputPath -Cmdlet $PSCmdlet -Path $file
        if ($written.ContainsKey($target)) {
            if ($Path) {
                $exception = [System.InvalidOperationException]::new(
                    "$target already holds scheme $($written[$target]) from this call. " +
                    'Omit -Path to export each scheme to its own file.')
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $exception,
                        'ExportPathReused',
                        [System.Management.Automation.ErrorCategory]::ResourceExists,
                        $Guid))
                return
            }
            $target = Resolve-OutputPath -Cmdlet $PSCmdlet -Path "$name-$Guid.pow"
        }
        if (-not $PSCmdlet.ShouldProcess("$Guid -> $target", 'Export power scheme')) { return }

        $arguments = @('/export', '{output}', $Guid.ToString())
        $exportParams = @{
            Cmdlet       = $PSCmdlet
            ArgumentList = $arguments
            Target       = $target
            ErrorId      = 'ExportNotCreated'
        }
        Invoke-PowerCfgOutputFile @exportParams
        $written[$target] = $Guid
    }
}
