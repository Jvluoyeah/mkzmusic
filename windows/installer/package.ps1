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
$expectedLangHash = 'E0B0B350E2245F3C5E65586DFE43D574F6E7F06F2261149ABA284954B3FC9A8D'
New-Item -ItemType Directory -Force (Split-Path $lang) | Out-Null
$hasValidLang = (Test-Path $lang) -and ((Get-FileHash $lang).Hash -eq $expectedLangHash)
if (!$hasValidLang) {
  $langUrls = @(
    'https://raw.githubusercontent.com/jrsoftware/issrc/6ef32198ef1f7b7b375cd4b6b90896c2a58eb4c2/Files/Languages/ChineseSimplified.isl',
    'https://cdn.jsdelivr.net/gh/jrsoftware/issrc@6ef32198ef1f7b7b375cd4b6b90896c2a58eb4c2/Files/Languages/ChineseSimplified.isl'
  )
  $lastError = $null
  for ($attempt = 1; $attempt -le 3 -and !$hasValidLang; $attempt++) {
    foreach ($url in $langUrls) {
      try {
        Invoke-WebRequest $url -OutFile $lang -TimeoutSec 30
        if ((Get-FileHash $lang).Hash -eq $expectedLangHash) {
          $hasValidLang = $true
          break
        }
      } catch {
        $lastError = $_
      }
    }
    if (!$hasValidLang -and $attempt -lt 3) {
      Start-Sleep -Seconds (5 * $attempt)
    }
  }
  if (!$hasValidLang) {
    if ($lastError) { throw $lastError }
    throw 'Failed to download ChineseSimplified.isl'
  }
}
if ((Get-FileHash $lang).Hash -ne $expectedLangHash) { throw 'Translation checksum mismatch' }
& $Compiler /Qp "/DVersion=$version" "/DPayload=$payload" "/DChinese=$lang" "/DCRT=$($crt.FullName)" "/O$out" "$PSScriptRoot\player.iss"
if ($LASTEXITCODE) { throw 'Windows installer compilation failed' }
