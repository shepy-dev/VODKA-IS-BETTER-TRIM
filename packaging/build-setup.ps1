#requires -Version 7.2
<#
.SYNOPSIS
Package a matched pair of fork release builds with NSIS and verify with 7-Zip.
.EXAMPLE
pwsh -File packaging/build-setup.ps1 -ShaderDir dist/vodka-win64/shader-replace
#>
[CmdletBinding()]
param(
    [string]$ShaderDir,
    [string]$RuntimeDir,
    [string]$MakeNsis = "${env:ProgramFiles(x86)}\NSIS\makensis.exe",
    [string]$SevenZip = "$env:ProgramFiles\7-Zip\7z.exe"
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = (Resolve-Path "$PSScriptRoot\..").Path
if (!$RuntimeDir) { $RuntimeDir = "$root\target\setup-notices" }
if (!$ShaderDir) {
    $ShaderDir = "$root\dist\vodka-win64\shader-replace"
    if (!(Test-Path -LiteralPath $ShaderDir)) {
        $packs = @(Get-ChildItem "$root\target" -Directory -Filter 'playtest-*' |
            ForEach-Object { Get-Item "$($_.FullName)\shader-replace" -ErrorAction SilentlyContinue })
        if ($packs.Count -ne 1) { throw 'Specify -ShaderDir with the compiled shader-replace directory.' }
        $ShaderDir = $packs[0].FullName
    }
}
$ShaderDir = (Resolve-Path -LiteralPath $ShaderDir).Path
foreach ($tool in $MakeNsis,$SevenZip) {
    if (!(Test-Path -LiteralPath $tool -PathType Leaf)) { throw "Missing tool: $tool" }
}
$version = (Get-Content "$root\launcher\package.json" -Raw | ConvertFrom-Json).version
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Unexpected version' }
foreach ($path in 'apps/larp/Cargo.toml','launcher/src-tauri/Cargo.toml') {
    if ((Get-Content "$root\$path" -Raw) -notmatch ('(?m)^version\s*=\s*"' + [regex]::Escape($version) + '"')) {
        throw "Version mismatch in $path"
    }
}
$stage = "$root\target\installer-$([guid]::NewGuid().ToString('N'))"
$payload = "$stage\payload"
[IO.Directory]::CreateDirectory($payload) | Out-Null
Write-Host "Staging at $stage"
$files = @{}
function Add-PayloadFile([string]$Name, [string]$Source) {
    if ($Name -notmatch '^[A-Za-z0-9_./-]+$' -or $Name.Contains('..') -or $files.ContainsKey($Name)) {
        throw "Invalid or duplicate entry: $Name"
    }
    $item = Get-Item -LiteralPath $Source -Force
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Expected regular file: $Source"
    }
    $dest = "$payload\$Name"
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest)) | Out-Null
    [IO.File]::Copy($item.FullName,$dest)
    $files[$Name] = (Get-FileHash -LiteralPath $dest).Hash.ToLowerInvariant()
}
function Get-PayloadBuildId([string]$Binary) {
    $ids = [regex]::Matches($Binary,'VODKA-BUILD-ID:([a-f0-9]{12}-\d{14});')
    if ($ids.Count -ne 1) { throw 'Missing or ambiguous release Build ID' }
    $ids[0].Groups[1].Value
}

Add-PayloadFile 'vodka.exe' "$root\target\x86_64-pc-windows-msvc\release\vodka.exe"
Add-PayloadFile 'vodka-launcher.exe' "$root\launcher\src-tauri\target\release\larp-launcher.exe"
$core = [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes("$payload\vodka.exe"))
$launcher = [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes("$payload\vodka-launcher.exe"))
$id = Get-PayloadBuildId $core
if ($id -ne (Get-PayloadBuildId $launcher)) { throw 'Launcher/runtime Build ID mismatch' }
foreach ($flag in 'VODKA_VRAM_TRIM_8GB','DXGI memory','dlss_allocated_bytes') {
    if (!$core.Contains($flag)) { throw "Missing runtime feature: $flag" }
}
# Both markers are generated here. No local profile or preferences are copied.
[IO.File]::WriteAllText("$stage\portable",'')
[IO.File]::WriteAllText("$stage\build",$id)
Add-PayloadFile 'vodka-portable.txt' "$stage\portable"
Add-PayloadFile 'vodka-better-install.txt' "$stage\build"
foreach ($name in 'LICENSE','README.md','CHANGELOG.md','scripts/get-runtimes.ps1') {
    Add-PayloadFile $name "$root\$name"
}
$licenses = @{
    'Archivo-OFL.txt' = 'crates/larp-overlay/assets/OFL.txt'
    'D3D12MA-LICENSE.txt' = 'crates/larp-gpu/d3d12ma/LICENSE.txt'
    'D3D12MA-NOTICES.txt' = 'crates/larp-gpu/d3d12ma/NOTICES.txt'
    'NIS-LICENSE.txt' = 'crates/larp-gpu/src/nis/LICENSE.txt'
    'VI-Ultrawide-CREDITS.txt' = 'crates/larp-ultrawide/CREDITS.txt'
}
foreach ($name in $licenses.Keys) { Add-PayloadFile "licenses/$name" "$root/$($licenses[$name])" }

# Reuse the project's publisher signatures and SHA256 pins, downloading only missing components.
& {
    # The upstream runtime catalog uses optional Folder and Signer keys.
    Set-StrictMode -Off
    & "$root\scripts\get-runtimes.ps1" -Destination $RuntimeDir -Components D3D12,SDL3,DLSS,DLSSRR,Streamline
}
$runtimeFiles = @(
    'SDL3.dll','sdl3-license.txt','D3D12/D3D12Core.dll','D3D12/LICENSE.txt','D3D12/LICENSE-CODE.txt',
    'dlss/nvngx_dlss.dll','dlss/nvngx_dlssd.dll','dlss/LICENSE.txt',
    'streamline/sl.interposer.dll','streamline/sl.common.dll','streamline/sl.dlss_g.dll',
    'streamline/sl.reflex.dll','streamline/sl.pcl.dll','streamline/nvngx_dlssg.dll',
    'streamline/license.txt','streamline/3rd-party-licenses.md',
    'streamline/nvngx_dlss.license.txt','streamline/reflex.license.txt'
)
foreach ($name in $runtimeFiles) { Add-PayloadFile $name "$RuntimeDir\$name" }

# Same ordinal path + NUL + binary digest fingerprint as scripts/build-release.ps1.
$names = [string[]]@(Get-ChildItem -LiteralPath $ShaderDir -File -Recurse -Force | ForEach-Object {
    [IO.Path]::GetRelativePath($ShaderDir,$_.FullName).Replace('\','/')
})
[Array]::Sort($names,[StringComparer]::Ordinal)
$pack = [Security.Cryptography.IncrementalHash]::CreateHash('SHA256')
try {
    foreach ($name in $names) {
        if ($name -cnotmatch '^[a-f0-9]{16}\.(compute|pixel|vertex|mesh)\.(dxil|views|interface|cbvs|srvs|tsrvs|tuavs)$' -and
            $name -cne 'nvidia-od/191ecaed66eea3b1.compute.dxil') { throw "Unexpected shader: $name" }
        Add-PayloadFile "shader-replace/$name" "$ShaderDir\$name"
        $pack.AppendData([Text.Encoding]::UTF8.GetBytes($name))
        $pack.AppendData([byte[]]@(0))
        $pack.AppendData([Convert]::FromHexString($files["shader-replace/$name"]))
    }
    $fingerprint = [Convert]::ToHexString($pack.GetHashAndReset()).ToLowerInvariant()
} finally { $pack.Dispose() }
if (!$names.Count -or !$launcher.Contains($fingerprint)) { throw "Wrong shader pack for launcher: $fingerprint" }
$entries = $files.Keys | Sort-Object
$manifest = foreach ($name in $entries) { "$($files[$name])  $name" }
[IO.File]::WriteAllLines("$stage\SHA256SUMS.txt",[string[]]$manifest)
Add-PayloadFile 'SHA256SUMS.txt' "$stage\SHA256SUMS.txt"
$deletes = foreach ($name in $files.Keys) { 'Delete "$INSTDIR\' + $name.Replace('/','\') + '"' }
$deletes += 'RMDir "$INSTDIR\shader-replace\nvidia-od"'
Set-Content "$stage\uninstall-files.nsh" -Value $deletes -Encoding ascii

$exe = "$stage\VODKA-Setup.exe"
& $MakeNsis /V2 /DFORK "/DVERSION=$version" "/DPAYLOAD=$payload" "/DOUTFILE=$exe" `
    "/DICON=$root\launcher\src-tauri\icons\icon.ico" "/DUNINSTALL_FILES=$stage\uninstall-files.nsh" `
    "$root\scripts\vodka-setup.nsi"
if ($LASTEXITCODE -ne 0 -or !(Test-Path $exe)) { throw 'NSIS compilation failed' }
$check = "$stage\extracted"
& $SevenZip x -y "-o$check" $exe | Out-Null
if ($LASTEXITCODE -ne 0) { throw '7-Zip extraction failed' }
foreach ($name in $files.Keys) {
    if ((Get-FileHash -LiteralPath "$check\$name").Hash -ne $files[$name]) { throw "Changed file: $name" }
}
foreach ($file in Get-ChildItem -LiteralPath $check -File -Recurse -Force) {
    $name = [IO.Path]::GetRelativePath($check,$file.FullName).Replace('\','/')
    if (!$files.ContainsKey($name) -and $name -notlike '$PLUGINSDIR/*' -and $name -ne 'Uninstall.exe') {
        throw "Unexpected installer file: $name"
    }
}
[IO.Directory]::CreateDirectory("$root\dist") | Out-Null
$out = "$root\dist\VODKA-Setup.exe"
[IO.File]::Move($exe,$out,$true)
$sha = (Get-FileHash -LiteralPath $out).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$out.sha256","$sha  VODKA-Setup.exe")
Write-Host "Verified $($files.Count) files, $($names.Count) shaders, v$version build $id"
Write-Host "$out ($sha)"
