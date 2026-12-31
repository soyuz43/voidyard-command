param(
	[ValidateSet("game", "editor", "test")]
	[string]$Mode = "game",
	[string]$Godot = $env:GODOT_BIN
)

$ErrorActionPreference = "Stop"
$projectRoot = $PSScriptRoot
$defaultConsole = "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe"
$defaultGui = "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe"

if ($Godot) {
	$executable = $Godot
} elseif ($Mode -eq "test") {
	$executable = if (Test-Path -LiteralPath $defaultConsole) { $defaultConsole } else { "godot" }
} else {
	$executable = if (Test-Path -LiteralPath $defaultGui) { $defaultGui } else { "godot" }
}

if (-not (Test-Path -LiteralPath $executable) -and -not (Get-Command $executable -ErrorAction SilentlyContinue)) {
	throw "Godot executable not found: $executable. Pass -Godot <path> or set GODOT_BIN."
}

switch ($Mode) {
	"game" {
		& $executable --path $projectRoot
		exit $LASTEXITCODE
	}
	"editor" {
		& $executable --path $projectRoot --editor
		exit $LASTEXITCODE
	}
	"test" {
		& $executable --headless --path $projectRoot --script res://tests/smoke_test.gd
		if ($LASTEXITCODE -ne 0) {
			exit $LASTEXITCODE
		}
		& $executable --headless --path $projectRoot res://tests/runtime_smoke.tscn
		if ($LASTEXITCODE -ne 0) {
			exit $LASTEXITCODE
		}
		& $executable --headless --path $projectRoot res://tests/damage_control_scenario.tscn
		if ($LASTEXITCODE -ne 0) {
			exit $LASTEXITCODE
		}
		& $executable --headless --path $projectRoot res://tests/argus_battle_scenario.tscn
		if ($LASTEXITCODE -ne 0) {
			exit $LASTEXITCODE
		}
		& $executable --headless --path $projectRoot res://tests/carrier_battle_scenario.tscn
		if ($LASTEXITCODE -ne 0) {
			exit $LASTEXITCODE
		}
		& $executable --headless --path $projectRoot res://tests/gameplay_loop_scenario.tscn
		exit $LASTEXITCODE
	}
}
