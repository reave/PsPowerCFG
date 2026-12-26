function Invoke-PowerCfg {
    <#
    .SYNOPSIS
        Runs powercfg.exe in-process-launched mode with stdout/stderr captured in
        memory. Used only for options that have no public Win32 API.
    .DESCRIPTION
        Uses System.Diagnostics.Process directly instead of Start-Process: no temp
        files, no shared file names across concurrent runs, and the exit code and
        error text are always surfaced.

        Throws a terminating error in the calling cmdlet on a non-zero exit code.
        Returns stdout as a string.
    .EXAMPLE
        $text = Invoke-PowerCfg -Cmdlet $PSCmdlet -ArgumentList '/requests'

        Runs powercfg.exe /requests and returns its standard output. A non-zero exit
        code stops the calling public function with a PowerCfgFailed error.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The caller's $PSCmdlet, so the error is attributed to the public function.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        # powercfg.exe arguments, one per element. Each is quoted as needed.
        [Parameter(Mandatory = $true)]
        [string[]]$ArgumentList,

        # Working directory for powercfg.exe. Some options write relative files there.
        [string]$WorkingDirectory,

        # Return the output even when powercfg.exe fails, for options that also fail when
        # there is nothing to list.
        [switch]$IgnoreExitCode
    )

    # Windows PowerShell 5.1 has no ProcessStartInfo.ArgumentList, so build a
    # correctly quoted command line (CommandLineToArgvW rules).
    $quoted = foreach ($arg in $ArgumentList) {
        if ($arg -notmatch '[\s"]' -and $arg.Length -gt 0) { $arg; continue }
        $sb = [System.Text.StringBuilder]::new('"')
        $slashes = 0
        foreach ($ch in $arg.ToCharArray()) {
            if ($ch -eq '\') { $slashes++; continue }
            if ($ch -eq '"') { [void]$sb.Append('\', $slashes * 2 + 1) }
            elseif ($slashes) { [void]$sb.Append('\', $slashes) }
            $slashes = 0
            [void]$sb.Append($ch)
        }
        [void]$sb.Append('\', $slashes * 2).Append('"')
        $sb.ToString()
    }

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = [System.IO.Path]::Combine([System.Environment]::SystemDirectory, 'powercfg.exe')
    $psi.Arguments = $quoted -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }

    Write-Verbose -Message "powercfg.exe $($psi.Arguments)"
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $psi
    $started = $false
    try {
        [void]$process.Start()
        $started = $true
        # Read both pipes asynchronously so neither can fill and deadlock.
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        # Wait in short steps: PowerShell cannot stop a pipeline (Ctrl+C) inside a
        # blocking .NET call, only between statements.
        while (-not $process.WaitForExit(100)) { continue }
        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        $exitCode = $process.ExitCode
    } finally {
        if ($started -and -not $process.HasExited) {
            $process.Kill()
            $process.WaitForExit()
            if ($ArgumentList -contains '/energy') { [void][PsPowerCfg.EnergyTraceSession]::Stop() }
        }
        $process.Dispose()
    }

    if ($exitCode -ne 0 -and $IgnoreExitCode) {
        Write-Verbose -Message "powercfg.exe exited with code $exitCode`: $("$stderr $stdout".Trim())"
    } elseif ($exitCode -ne 0) {
        $message = (($stderr, $stdout) | Where-Object -FilterScript { $_ -and $_.Trim() } | Select-Object -First 1)
        if (-not $message) { $message = 'no output' }
        $exception = [System.ComponentModel.Win32Exception]::new(
            $exitCode, "powercfg.exe $($psi.Arguments) failed with exit code $exitCode`: $($message.Trim())")
        $record = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'PowerCfgFailed',
            [System.Management.Automation.ErrorCategory]::InvalidResult,
            $ArgumentList)
        $Cmdlet.ThrowTerminatingError($record)
    }
    $stdout
}
