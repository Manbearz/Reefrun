# Runs every tools/test_*.gd in its own process and records that process's
# ExitCode. A log that contains an earlier "ok" is not a pass when the process
# exits non-zero, times out, or reports a script error.
param(
    [int]$TimeoutMs = 1200000
)

$ErrorActionPreference = "Stop"
$godot = "C:\Users\civis\AppData\Local\Temp\crownquest-godot\Godot_v4.7.2-stable_win64_console.exe"
$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $root "project.godot"))) {
    $root = "C:\Users\civis\Documents\LunarEnt\GodotGames\Reefrun"
}
$outDir = Join-Path $root "tools\output\regression"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$projectFile = Join-Path $root "project.godot"
$projectSnapshot = Join-Path $outDir "project.godot.snapshot"
Copy-Item $projectFile $projectSnapshot -Force
$projectHash = (Get-FileHash $projectSnapshot -Algorithm SHA256).Hash
$projectMutations = 0
$tests = Get-ChildItem (Join-Path $root "tools\test_*.gd") | Sort-Object Name
$summary = New-Object System.Collections.Generic.List[string]
$failed = 0
$timedOut = 0
$passed = 0

foreach ($test in $tests) {
    $name = $test.BaseName
    $app = Join-Path $env:TEMP ("reefrun-reg-" + $name + "-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $app | Out-Null
    $log = Join-Path $outDir ($name + ".log")
    $err = Join-Path $outDir ($name + ".err")
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $godot
    $psi.Arguments = "--headless --path `"$root`" -s `"res://tools/$($test.Name)`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $root
    $psi.EnvironmentVariables["APPDATA"] = $app
    $psi.EnvironmentVariables["LOCALAPPDATA"] = $app
    $psi.EnvironmentVariables["REEFRUN_SEAL_NETWORK"] = "1"
    if ((Get-FileHash $projectFile -Algorithm SHA256).Hash -ne $projectHash) {
        Copy-Item $projectSnapshot $projectFile -Force
        $projectMutations++
        Write-Host "restored project.godot before $name"
    }
    # Godot's ProjectSettings.save() rewrites project.godot and drops any
    # value that matches an engine default, including physics_ticks_per_second=60.
    # Tests may load editor code, so the file stays read-only until the process ends.
    attrib +R $projectFile | Out-Null
    try {
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $finished = $proc.WaitForExit($TimeoutMs)
    if (-not $finished) {
        try { $proc.Kill($true) } catch { try { $proc.Kill() } catch {} }
        $proc.WaitForExit()
        $timedOut++
        $failed++
        $code = "timeout"
    } else {
        $code = [string]$proc.ExitCode
    }
    $stdoutTask.Wait(10000) | Out-Null
    $stderrTask.Wait(10000) | Out-Null
    $stdout = ""
    $stderr = ""
    try { $stdout = $stdoutTask.Result } catch {}
    try { $stderr = $stderrTask.Result } catch {}
    Set-Content -Path $log -Value $stdout -Encoding utf8
    Set-Content -Path $err -Value $stderr -Encoding utf8
    $combined = $stdout + "`n" + $stderr
    $scriptError = $combined -match "SCRIPT ERROR" -or $combined -match "Parse Error" -or $combined -match "Godot Engine crashed" -or $combined -match "Fatal error"
    $verdictFail = $combined -match "(?m)^\[.*\] (FAILED|FAIL)\s*$" -or $combined -match "(?m)^FAILED\s*$"
    $exitOk = $finished -and $proc.ExitCode -eq 0
    $status = "pass"
    if (-not $finished) {
        $status = "timeout"
    } elseif (-not $exitOk -or $scriptError -or $verdictFail) {
        $status = "fail"
        $failed++
    } else {
        $passed++
    }
    $line = "{0}`t{1}`texit={2}`t{3:n1}s" -f $status, $name, $code, ($sw.Elapsed.TotalSeconds)
    $summary.Add($line)
    Write-Host $line
    $proc.Dispose()
    } finally {
        attrib -R $projectFile | Out-Null
        if ((Get-FileHash $projectFile -Algorithm SHA256).Hash -ne $projectHash) {
            Copy-Item $projectSnapshot $projectFile -Force
            $projectMutations++
            Write-Host "restored project.godot after $name"
        }
    }
    Remove-Item -Recurse -Force $app -ErrorAction SilentlyContinue
}

attrib -R $projectFile | Out-Null
if ((Get-FileHash $projectFile -Algorithm SHA256).Hash -ne $projectHash) {
    Copy-Item $projectSnapshot $projectFile -Force
    $projectMutations++
}
$head = "passed=$passed failed=$failed timeouts=$timedOut scripts=$($tests.Count) project_mutations=$projectMutations"
Set-Content -Path (Join-Path $outDir "summary.txt") -Value (($head + "`n") + ($summary -join "`n")) -Encoding utf8
Write-Host $head
if ($failed -gt 0 -or $timedOut -gt 0 -or $projectMutations -gt 0) { exit 1 }
exit 0
