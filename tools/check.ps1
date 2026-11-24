param(
    [string]$GodotPath = $env:GODOT_PATH
)

$ErrorActionPreference = 'Stop'
$taskProjectRoot = Split-Path -Parent $PSScriptRoot
if (-not $GodotPath) {
    $taskGodotCommand = Get-Command godot,godot4 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($taskGodotCommand) { $GodotPath = $taskGodotCommand.Source }
}
if (-not $GodotPath -or -not (Test-Path -LiteralPath $GodotPath -PathType Leaf)) {
    throw 'Pass -GodotPath with the full Godot executable path, or set GODOT_PATH.'
}

$taskLogDir = Join-Path $taskProjectRoot '.godot\checks'
New-Item -ItemType Directory -Path $taskLogDir -Force | Out-Null

function Invoke-GodotCheck {
    param([string[]]$Arguments, [string]$Name)

    $taskStdout = Join-Path $taskLogDir "$Name.stdout.log"
    $taskStderr = Join-Path $taskLogDir "$Name.stderr.log"
    # Steam distributes a GUI executable: PowerShell's call operator may return
    # before it exits. Wait explicitly and use the process's real exit code.
    $taskProcess = Start-Process -FilePath $GodotPath -ArgumentList $Arguments `
        -WindowStyle Hidden -Wait -PassThru `
        -RedirectStandardOutput $taskStdout -RedirectStandardError $taskStderr
    Get-Content -LiteralPath $taskStdout
    Get-Content -LiteralPath $taskStderr
    if ($taskProcess.ExitCode -ne 0) {
        throw "$Name failed with exit code $($taskProcess.ExitCode)."
    }
    if (Select-String -LiteralPath $taskStderr -Pattern 'SCRIPT ERROR:|ERROR:' -Quiet) {
        throw "$Name reported Godot errors; see $taskStderr."
    }
}

# Regenerate imported resources and class metadata on a fresh checkout.
Invoke-GodotCheck -Name 'import' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--editor', '--import')
Invoke-GodotCheck -Name 'session' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_game_session.gd')
