function Invoke-PowerCfgOutputFile {
    <#
    .SYNOPSIS
        Runs a powercfg.exe option that writes a file, and returns the file only when
        this run wrote it.
    .DESCRIPTION
        Some options exit 0 without writing anything, e.g. /systemsleepdiagnostics on
        current Windows 11 builds, which only prints a deprecation notice. Checking
        that the target exists is not enough, because a file from an earlier run may be
        there. powercfg writes to a new name in the same folder instead, and the result
        replaces the target only when it exists. A failed run leaves an existing target
        as it was.
    .EXAMPLE
        $arguments = '/srumutil', '/output', '{output}', '/csv'
        Invoke-PowerCfgOutputFile -Cmdlet $PSCmdlet -ArgumentList $arguments -Target 'C:\Temp\srum.csv'

        Runs powercfg /srumutil and returns C:\Temp\srum.csv as a FileInfo. Stops the
        calling public function with a ReportNotCreated error when nothing was written.
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        # The caller's $PSCmdlet, so errors are attributed to the public function.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        # powercfg.exe arguments, option first. The element '{output}' stands for the file to write.
        [Parameter(Mandatory = $true)]
        [string[]]$ArgumentList,

        # Full path of the finished file.
        [Parameter(Mandatory = $true)]
        [string]$Target,

        # FullyQualifiedErrorId when powercfg exits 0 but writes nothing.
        [string]$ErrorId = 'ReportNotCreated'
    )

    $dir = [System.IO.Path]::GetDirectoryName($Target)
    # Keep the extension: powercfg may append its own to a name without one.
    $tempName = '{0}.tmp{1}' -f [System.Guid]::NewGuid().ToString('N'), [System.IO.Path]::GetExtension($Target)
    $temp = [System.IO.Path]::Combine($dir, $tempName)
    $arguments = foreach ($a in $ArgumentList) { if ($a -eq '{output}') { $temp } else { $a } }

    try {
        $stdout = Invoke-PowerCfg -Cmdlet $Cmdlet -ArgumentList $arguments -WorkingDirectory $dir
        if (-not [System.IO.File]::Exists($temp)) {
            $detail = ''
            if ($stdout -and $stdout.Trim()) {
                $said = foreach ($line in $stdout.Trim() -split '\r?\n') { $line.Trim() }
                $detail = ' powercfg said: ' + ($said -join ' ')
            }
            $exception = [System.IO.FileNotFoundException]::new(
                "powercfg $($ArgumentList[0]) exited 0 but did not create $Target.$detail", $Target)
            $Cmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    $ErrorId,
                    [System.Management.Automation.ErrorCategory]::InvalidResult,
                    $Target))
        }
        # .NET Framework has no File.Move overload that overwrites.
        [System.IO.File]::Delete($Target)
        [System.IO.File]::Move($temp, $Target)
    } finally {
        [System.IO.File]::Delete($temp)
    }
    [System.IO.FileInfo]::new($Target)
}
