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
Invoke-GodotCheck -Name 'art-sprites' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_art_sprites.gd')
Invoke-GodotCheck -Name 'session' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_game_session.gd')
Invoke-GodotCheck -Name 'lumber-manager' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_lumber_manager.gd')
Invoke-GodotCheck -Name 'ally-recovery' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_ally_recovery.gd')
Invoke-GodotCheck -Name 'rule-closeout' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_rule_closeout.gd')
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
    Invoke-GodotCheck -Name 'unit-selection' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_unit_selection.gd')
    Invoke-GodotCheck -Name 'ally-spacing' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_ally_spacing.gd')
    Invoke-GodotCheck -Name 'escort-orders' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_escort_orders.gd')
    Invoke-GodotCheck -Name 'civilian-enemy-passage' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_civilian_enemy_passage.gd')
    Invoke-GodotCheck -Name 'east-expansion' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_east_expansion.gd')
    Invoke-GodotCheck -Name 'sword-raider' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_sword_raider.gd')
    Invoke-GodotCheck -Name 'elite-swordsman' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_elite_swordsman.gd')
    Invoke-GodotCheck -Name 'spearman' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_spearman.gd')
    Invoke-GodotCheck -Name 'ranged-raiders' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_ranged_raiders.gd')
    Invoke-GodotCheck -Name 'ranged-integration' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_ranged_integration.gd')
    Invoke-GodotCheck -Name 'ground-soldier' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_ground_soldier.gd')
    Invoke-GodotCheck -Name 'ground-interception' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_ground_interception.gd')
    Invoke-GodotCheck -Name 'barracks-footprints' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_barracks_footprints.gd')
    Invoke-GodotCheck -Name 'barracks-integration' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_barracks_integration.gd')
    Invoke-GodotCheck -Name 'assault-carrier-actor' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_assault_carrier_actor.gd')
    Invoke-GodotCheck -Name 'assault-routes' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_assault_routes.gd')
    Invoke-GodotCheck -Name 'assault-carriers' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_assault_carriers.gd')
    Invoke-GodotCheck -Name 'carrier-projectiles' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_carrier_projectiles.gd')
    Invoke-GodotCheck -Name 'tutorial-outcome' -Arguments @('--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tests/test_tutorial_outcome.gd')
}
