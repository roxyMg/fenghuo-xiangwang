param(
    [string]$GodotPath = $env:GODOT_PATH,
    [switch]$RebuildMap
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
    $Arguments = @('--log-file', "`"$(Join-Path $taskLogDir "$Name.engine.log")`"") + $Arguments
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
if ($RebuildMap) {
    & python (Join-Path $taskProjectRoot 'tools\generate_yongchang_layout.py')
    if ($LASTEXITCODE -ne 0) { throw 'Map layout generation failed.' }
    & python (Join-Path $taskProjectRoot 'tools\generate_yongchang_layout.py') --compact
    if ($LASTEXITCODE -ne 0) { throw 'Compact map layout generation failed.' }
}
Invoke-GodotCheck -Name 'import' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--editor', '--import')
if ($RebuildMap) {
    Invoke-GodotCheck -Name 'map-bake' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tools/bake_yongchang_map.gd')
    Invoke-GodotCheck -Name 'compact-bake' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tools/bake_yongchang_map.gd', '--', '--compact')
}
Invoke-GodotCheck -Name 'session' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_game_session.gd')
if (Test-Path -LiteralPath (Join-Path $taskProjectRoot 'scenes\levels\yongchang_graybox.tscn')) {
    Invoke-GodotCheck -Name 'map' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_yongchang_map.gd')
    Invoke-GodotCheck -Name 'compact-map' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_yongchang_compact_map.gd')
    Invoke-GodotCheck -Name 'map-session' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_yongchang_session.gd')
    Invoke-GodotCheck -Name 'combat-prototype' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_combat_prototype.gd')
    Invoke-GodotCheck -Name 'signal-defense' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_signal_defense.gd')
    Invoke-GodotCheck -Name 'platform-battery' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_platform_battery.gd')
    Invoke-GodotCheck -Name 'gates' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_gates.gd')
    Invoke-GodotCheck -Name 'scout-intel' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_scout_intel.gd')
    Invoke-GodotCheck -Name 'player-health' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_player_health.gd')
    Invoke-GodotCheck -Name 'combat-debug-panel' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_combat_debug_panel.gd')
    Invoke-GodotCheck -Name 'gameplay-stages' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_gameplay_stages.gd')
    Invoke-GodotCheck -Name 'evacuation' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_evacuation.gd')
    Invoke-GodotCheck -Name 'civilian-gates' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_civilian_gates.gd')
    Invoke-GodotCheck -Name 'evacuation-integration' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_evacuation_integration.gd')
    Invoke-GodotCheck -Name 'roadblock' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_roadblock.gd')
    Invoke-GodotCheck -Name 'night-evacuation' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_night_evacuation.gd')
    Invoke-GodotCheck -Name 'follower-orders' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_follower_orders.gd')
    Invoke-GodotCheck -Name 'civilian-enemy-passage' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_civilian_enemy_passage.gd')
    Invoke-GodotCheck -Name 'east-expansion' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_east_expansion.gd')
}
# Generated art only depends on its own manifest, so it runs whether or not the map scene exists.
Invoke-GodotCheck -Name 'art-sprites' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_art_sprites.gd')
