param(
  [Parameter(Mandatory)][string]$ReleaseDir,
  [string]$OutputDir = 'dist',
  [string]$Compiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$payload = (Resolve-Path $ReleaseDir).Path
$version = (Select-String -Path "$root\pubspec.yaml" -Pattern '^version: (\d+\.\d+\.\d+)').Matches[0].Groups[1].Value
$actual = (Get-Item "$payload\MikazsukisPlaylist.exe").VersionInfo.ProductVersion
if ($actual.Split('+')[0] -ne $version) { throw "Unexpected version $actual for $version" }
foreach ($part in 'flutter_windows.dll','data\app.so','data\flutter_assets') {
  if (!(Test-Path "$payload\$part")) { throw "Missing $part" }
}
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
  Sort-Object { [version]$_.Parent.Parent.Name } -Descending | Select-Object -First 1
if (!$crt) { throw 'Visual C++ x64 redistributable files missing' }
$out = (New-Item -ItemType Directory -Force $OutputDir).FullName
$lang = "$root\build\ChineseSimplified.isl"
if (!(Test-Path $lang)) {
  Invoke-WebRequest 'https://raw.githubusercontent.com/jrsoftware/issrc/6ef32198ef1f7b7b375cd4b6b90896c2a58eb4c2/Files/Languages/ChineseSimplified.isl' -OutFile $lang
}
if ((Get-FileHash $lang).Hash -ne 'E0B0B350E2245F3C5E65586DFE43D574F6E7F06F2261149ABA284954B3FC9A8D') { throw 'Translation checksum mismatch' }
& $Compiler /Qp "/DVersion=$version" "/DPayload=$payload" "/DChinese=$lang" "/DCRT=$($crt.FullName)" "/O$out" "$PSScriptRoot\player.iss"
if ($LASTEXITCODE) { throw 'Windows installer compilation failed' }
