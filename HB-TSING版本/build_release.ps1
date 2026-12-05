# 打青合作社定制版。功能与当前希比相同，界面、名字和图标换成 TSING。
# 版本号跟仓库 pubspec.yaml，和主项目同一版。
# 产物：
#   HB-TSING版本\release\TSING-PM_Setup_{版本}.exe
#   HB-TSING版本\release\TSING-PM_{版本}.apk
param([switch]$ApkOnly, [switch]$WindowsOnly)
$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$IconBackup = Join-Path $env:TEMP "hibi_app_icon_backup.ico"
$RunnerIcon = Join-Path $ProjectRoot "windows\runner\resources\app_icon.ico"
$TsingIcon = Join-Path $PSScriptRoot "brand\app_icon.ico"
$AndroidRes = Join-Path $ProjectRoot "android\app\src\main\res"
$AndroidBackup = Join-Path $env:TEMP "hibi_android_res_backup"
$GradleFile = Join-Path $ProjectRoot "android\app\build.gradle"
$GradleBackup = Join-Path $env:TEMP "hibi_build.gradle.tsingbak"
Set-Location $ProjectRoot
$pubspec = Get-Content (Join-Path $ProjectRoot "pubspec.yaml") -Raw
if ($pubspec -notmatch 'version:\s*(\d+\.\d+\.\d+)\+(\d+)') { throw "无法从 pubspec.yaml 读取版本" }
$AppVersion = $Matches[1]
$BuildNumber = $Matches[2]

python (Join-Path $PSScriptRoot "make_icon.py")
if ($LASTEXITCODE -ne 0) { throw "图标生成失败" }

function Write-Utf8NoBom([string]$Path, [string]$Text) {
  $utf8 = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($Path, $Text, $utf8)
}

function Build-TsingApk {
  $strings = @(
    @{ Path = "values\strings.xml"; Name = "TSING-PM" },
    @{ Path = "values-zh\strings.xml"; Name = "青合作社-项目管理" }
  )
  if (Test-Path $AndroidBackup) { Remove-Item $AndroidBackup -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $AndroidBackup | Out-Null
  Copy-Item $GradleFile $GradleBackup -Force
  foreach ($item in $strings) {
    $src = Join-Path $AndroidRes $item.Path
    $destDir = Join-Path $AndroidBackup (Split-Path $item.Path -Parent)
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    Copy-Item $src (Join-Path $AndroidBackup $item.Path) -Force
    Write-Utf8NoBom $src @"
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="app_name">$($item.Name)</string>
</resources>
"@
  }
  $colorFiles = @(
    "values\colors.xml",
    "values-night\colors.xml"
  )
  foreach ($rel in $colorFiles) {
    $src = Join-Path $AndroidRes $rel
    if (Test-Path $src) {
      $destDir = Join-Path $AndroidBackup (Split-Path $rel -Parent)
      New-Item -ItemType Directory -Force -Path $destDir | Out-Null
      Copy-Item $src (Join-Path $AndroidBackup $rel) -Force
      Write-Utf8NoBom $src @"
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#F8FBFB</color>
</resources>
"@
    }
  }
  $brandRes = Join-Path $PSScriptRoot "brand\android-res"
  Get-ChildItem $brandRes -Directory | ForEach-Object {
    $target = Join-Path $AndroidRes $_.Name
    if (Test-Path $target) {
      Copy-Item $target (Join-Path $AndroidBackup $_.Name) -Recurse -Force
    }
    Copy-Item $_.FullName $target -Recurse -Force
  }
  $gradle = [System.IO.File]::ReadAllText($GradleFile).Replace('applicationId = "com.hibi.jideshi_hibi"', 'applicationId = "com.tsingcoop.tsing_pm"')
  Write-Utf8NoBom $GradleFile $gradle
  flutter build apk --release --dart-define=HIBI_EDITION=tsing --build-name="$AppVersion-TSING" --build-number=$BuildNumber
  if ($LASTEXITCODE -ne 0) { throw "flutter apk failed" }
  $outDir = Join-Path $PSScriptRoot "release"
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null
  Copy-Item "build\app\outputs\flutter-apk\app-release.apk" (Join-Path $outDir "TSING-PM_$AppVersion.apk") -Force
}

try {
  $env:HIBI_EDITION = "tsing"
  if (-not $WindowsOnly) {
    Build-TsingApk
  }
  if (-not $ApkOnly) {
    Copy-Item $RunnerIcon $IconBackup -Force
    Copy-Item $TsingIcon $RunnerIcon -Force
    if (Test-Path "build\windows") {
      Remove-Item "build\windows" -Recurse -Force
    }
    flutter build windows --release --dart-define=HIBI_EDITION=tsing
    if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }
    $iscc = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    if (-not (Test-Path $iscc)) { throw "未找到 Inno Setup: $iscc" }
    & $iscc "/DMyAppVersion=$AppVersion" (Join-Path $PSScriptRoot "TSING-PM_setup.iss")
    if ($LASTEXITCODE -ne 0) { throw "安装包编译失败" }
  }
}
finally {
  if (Test-Path $IconBackup) { Copy-Item $IconBackup $RunnerIcon -Force }
  if (Test-Path $GradleBackup) { Copy-Item $GradleBackup $GradleFile -Force }
  if (Test-Path $AndroidBackup) {
    Copy-Item "$AndroidBackup\*" $AndroidRes -Recurse -Force
    Remove-Item $AndroidBackup -Recurse -Force
  }
  Remove-Item Env:HIBI_EDITION -ErrorAction SilentlyContinue
}
Write-Host "完成。安装包在 HB-TSING版本\release"
