function Export-EnergyTrace {
    <#
    .SYNOPSIS
        Records a trace of system behavior without analyzing it. Equivalent to
        powercfg /energy /trace.
    .DESCRIPTION
        Writes an event trace log (.etl) that Windows Performance Analyzer can open. Use
        Export-EnergyReport for the analyzed report.

        There is no public Win32 API for this, so this calls powercfg.exe. Requires an
        elevated session.
    .EXAMPLE
        Export-EnergyTrace -Duration 30 -OutFile C:\Temp\idle.etl

        Records 30 seconds of system behavior and returns the trace file.
    .OUTPUTS
        System.IO.FileInfo
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        # Trace path. Relative paths resolve against the current PowerShell location. The
        # extension is corrected to .etl. Default: .\energy-trace.etl.
        [Parameter(Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$OutFile = 'energy-trace.etl',

        # Seconds to observe the system. Default 60.
        [ValidateRange(1, 3600)]
        [int]$Duration = 60
    )

    Assert-IsAdmin -Cmdlet $PSCmdlet
    $target = Resolve-OutputPath -Cmdlet $PSCmdlet -Path $OutFile -Extension '.etl'
    # powercfg takes a folder and always writes energy-trace.etl. A new folder next to the
    # target keeps it from replacing a trace that is already there.
    $folderName = [System.Guid]::NewGuid().ToString('N') + '.tmp'
    $folder = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($target), $folderName)
    [void][System.IO.Directory]::CreateDirectory($folder)
    try {
        $arguments = @('/energy', '/trace', '/d', $folder, '/duration', "$Duration")
        $stdout = Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList $arguments -WorkingDirectory $folder
        $trace = [System.IO.Path]::Combine($folder, 'energy-trace.etl')
        if (-not [System.IO.File]::Exists($trace)) {
            $exception = [System.IO.FileNotFoundException]::new(
                "powercfg /energy /trace exited 0 but did not create a trace. powercfg said: $stdout", $target)
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'ReportNotCreated',
                    [System.Management.Automation.ErrorCategory]::InvalidResult,
                    $target))
        }
        [System.IO.File]::Delete($target)
        [System.IO.File]::Move($trace, $target)
    } finally {
        [System.IO.Directory]::Delete($folder, $true)
    }
    [System.IO.FileInfo]::new($target)
}
