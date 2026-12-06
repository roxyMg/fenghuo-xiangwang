param(
    [string]$GodotPath = $env:GODOT_PATH,
    [switch]$RebuildMap
)

$ErrorActionPreference = 'Stop'
$taskProjectRoot = Split-Path -Parent $PSScriptRoot
if (-not $GodotPath) {
    $taskGodotCommand = Get-Command godot, godot4 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($taskGodotCommand) {
        $GodotPath = $taskGodotCommand.Source
    }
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

# Keep check names and scripts together; every suite uses the same launch contract.
function Invoke-GodotScriptChecks {
    param([System.Collections.IDictionary]$Checks)

    foreach ($taskCheck in $Checks.GetEnumerator()) {
        Invoke-GodotCheck -Name $taskCheck.Key -Arguments @(
            '--headless', '--path', "`"$taskProjectRoot`"", '--script', $taskCheck.Value
        )
    }
}

$taskPythonCommand = Get-Command python, python3 -CommandType Application -ErrorAction SilentlyContinue |
    Select-Object -First 1
if ($taskPythonCommand) {
    & $taskPythonCommand.Source (Join-Path $taskProjectRoot 'tools\audit_scripts.py') `
        --json (Join-Path $taskLogDir 'script_audit.json')
    if ($LASTEXITCODE -ne 0) {
        throw 'Script conventions audit failed; see .godot/checks/script_audit.json.'
    }
} else {
    Write-Output 'Script audit skipped: python/python3 unavailable; continuing Godot checks.'
}

# Regenerate imported resources and class metadata on a fresh checkout.
if ($RebuildMap) {
    & python (Join-Path $taskProjectRoot 'tools\generate_yongchang_layout.py')
    if ($LASTEXITCODE -ne 0) {
        throw 'Map layout generation failed.'
    }
    & python (Join-Path $taskProjectRoot 'tools\generate_yongchang_layout.py') --compact
    if ($LASTEXITCODE -ne 0) {
        throw 'Compact map layout generation failed.'
    }
}
Invoke-GodotCheck -Name 'import' -Arguments @(
    '--headless', '--path', "`"$taskProjectRoot`"", '--editor', '--import'
)
if ($RebuildMap) {
    Invoke-GodotCheck -Name 'map-bake' -Arguments @(
        '--headless', '--path', "`"$taskProjectRoot`"", '--script', 'res://tools/bake_yongchang_map.gd'
    )
    Invoke-GodotCheck -Name 'compact-bake' -Arguments @(
        '--headless', '--path', "`"$taskProjectRoot`"", '--script',
        'res://tools/bake_yongchang_map.gd', '--', '--compact'
    )
}
Invoke-GodotScriptChecks -Checks ([ordered]@{
    'art-sprites' = 'res://tests/test_art_sprites.gd'
    'user-art' = 'res://tests/test_user_art.gd'
    'session' = 'res://tests/test_game_session.gd'
    'lumber-manager' = 'res://tests/test_lumber_manager.gd'
    'ally-recovery' = 'res://tests/test_ally_recovery.gd'
    'rule-closeout' = 'res://tests/test_rule_closeout.gd'
})
if (Test-Path -LiteralPath (Join-Path $taskProjectRoot 'scenes\levels\yongchang_graybox.tscn')) {
    Invoke-GodotScriptChecks -Checks ([ordered]@{
        'map' = 'res://tests/test_yongchang_map.gd'
        'compact-map' = 'res://tests/test_yongchang_compact_map.gd'
        'map-session' = 'res://tests/test_yongchang_session.gd'
        'combat-prototype' = 'res://tests/test_combat_prototype.gd'
        'signal-defense' = 'res://tests/test_signal_defense.gd'
        'platform-battery' = 'res://tests/test_platform_battery.gd'
        'gates' = 'res://tests/test_gates.gd'
        'scout-intel' = 'res://tests/test_scout_intel.gd'
        'player-health' = 'res://tests/test_player_health.gd'
        'combat-debug-panel' = 'res://tests/test_combat_debug_panel.gd'
        'gameplay-stages' = 'res://tests/test_gameplay_stages.gd'
        'evacuation' = 'res://tests/test_evacuation.gd'
        'civilian-gates' = 'res://tests/test_civilian_gates.gd'
        'evacuation-integration' = 'res://tests/test_evacuation_integration.gd'
        'roadblock' = 'res://tests/test_roadblock.gd'
        'night-evacuation' = 'res://tests/test_night_evacuation.gd'
        'follower-orders' = 'res://tests/test_follower_orders.gd'
        'unit-selection' = 'res://tests/test_unit_selection.gd'
        'ally-spacing' = 'res://tests/test_ally_spacing.gd'
        'bridge-traffic' = 'res://tests/test_bridge_traffic.gd'
        'escort-orders' = 'res://tests/test_escort_orders.gd'
        'civilian-enemy-passage' = 'res://tests/test_civilian_enemy_passage.gd'
        'east-expansion' = 'res://tests/test_east_expansion.gd'
        'sword-raider' = 'res://tests/test_sword_raider.gd'
        'elite-swordsman' = 'res://tests/test_elite_swordsman.gd'
        'spearman' = 'res://tests/test_spearman.gd'
        'ranged-raiders' = 'res://tests/test_ranged_raiders.gd'
        'ranged-bridge' = 'res://tests/test_ranged_bridge.gd'
        'ranged-integration' = 'res://tests/test_ranged_integration.gd'
        'ground-soldier' = 'res://tests/test_ground_soldier.gd'
        'ground-interception' = 'res://tests/test_ground_interception.gd'
        'barracks-footprints' = 'res://tests/test_barracks_footprints.gd'
        'barracks-integration' = 'res://tests/test_barracks_integration.gd'
        'assault-carrier-actor' = 'res://tests/test_assault_carrier_actor.gd'
        'assault-routes' = 'res://tests/test_assault_routes.gd'
        'assault-carriers' = 'res://tests/test_assault_carriers.gd'
        'carrier-projectiles' = 'res://tests/test_carrier_projectiles.gd'
        'tutorial-outcome' = 'res://tests/test_tutorial_outcome.gd'
        'main-menu' = 'res://tests/test_main_menu.gd'
        'camera-bounds' = 'res://tests/test_map_camera_bounds.gd'
        'battle-hud' = 'res://tests/test_battle_hud.gd'
        'wave-schedule' = 'res://tests/test_wave_schedule.gd'
        'wave-editor' = 'res://tests/test_wave_editor.gd'
        'tiger-emplacement' = 'res://tests/test_tiger_emplacement.gd'
        'defense-command' = 'res://tests/test_defense_command.gd'
        'day-night-lighting' = 'res://tests/test_day_night_lighting.gd'
        'building-demolition' = 'res://tests/test_building_demolition.gd'
        'offscreen-warning' = 'res://tests/test_offscreen_enemy_warning.gd'
        'supplied-world-art' = 'res://tests/test_supplied_world_art.gd'
        'dawn-arrow-rules' = 'res://tests/test_dawn_and_arrow_rules.gd'
    })
}
