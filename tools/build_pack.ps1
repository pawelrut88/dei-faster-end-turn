# Builds build\@@@@@@PAW_dei_supply_pop.pack from pack_src\lua_scripts (Lua files only). It syntax-checks the Lua first,
# then lists the pack and prints its md5. It installs nothing.
# Usage: powershell -File tools\build_pack.ps1 -Rpfm "C:\path\to\rpfm_cli.exe" -Luac "C:\path\to\luac5.1.exe"
param(
  [Parameter(Mandatory = $true)][string]$Rpfm,
  [Parameter(Mandatory = $true)][string]$Luac
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$name = "@@@@@@PAW_dei_supply_pop.pack"
$src = Join-Path $root "pack_src\lua_scripts"
$out = Join-Path $root "build"
New-Item -ItemType Directory -Force $out | Out-Null
$pack = Join-Path $out $name
& $Luac -p (Get-ChildItem $src -Filter *.lua | ForEach-Object FullName)
if ($LASTEXITCODE -ne 0) { throw "luac failed" }
if (Test-Path $pack) { Remove-Item $pack }
& $Rpfm --game rome_2 pack create -p $pack 2>&1 | Out-Null
foreach ($f in Get-ChildItem $src -Filter *.lua) {
  & $Rpfm --game rome_2 pack add -p $pack -f "$($f.FullName);lua_scripts/$($f.Name)" 2>&1 | Out-Null
}
& $Rpfm --game rome_2 pack list -p $pack 2>&1 | Where-Object { $_ -notmatch "\[INFO\]" }
"$name md5 $((Get-FileHash $pack -Algorithm MD5).Hash)  size $((Get-Item $pack).Length)"
