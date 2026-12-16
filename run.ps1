param(
	[ValidateSet("game", "editor", "test")]
	[string]$Mode = "game",
	[string]$Godot = $env:GODOT_BIN
)

$ErrorActionPreference = "Stop"
$projectRoot = $PSScriptRoot

if (-not $Godot) {
	$defaultConsole = "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe"
	if (Test-Path -LiteralPath $defaultConsole) {
		$Godot = $defaultConsole
	} else {
		$Godot = "godot"
	}
}

if (-not (Test-Path -LiteralPath $Godot) -and -not (Get-Command $Godot -ErrorAction SilentlyContinue)) {
	throw "Godot executable not found: $Godot. Pass -Godot <path> or set GODOT_BIN."
}

switch ($Mode) {
	"game" {
		& $Godot --path $projectRoot
		exit $LASTEXITCODE
	}
	"editor" {
		$editor = $Godot -replace "_console\.exe$", ".exe"
		if (-not (Test-Path -LiteralPath $editor)) {
			$editor = $Godot
		}
		& $editor --path $projectRoot --editor
		exit $LASTEXITCODE
	}
	"test" {
		& $Godot --headless --path $projectRoot --script res://tests/smoke_test.gd
		if ($LASTEXITCODE -ne 0) {
			exit $LASTEXITCODE
		}
		& $Godot --headless --path $projectRoot res://tests/runtime_smoke.tscn
		exit $LASTEXITCODE
	}
}
