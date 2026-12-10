[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $FlutterRoot,
    [Parameter(Mandatory)]
    [string] $DevEcoRoot,
    [ValidateSet('debug', 'profile', 'release')]
    [string] $Mode = 'release',
    [ValidateSet('ohos-arm64', 'ohos-x64')]
    [string] $TargetPlatform = 'ohos-arm64',
    [ValidateSet('hap', 'app')]
    [string] $Package = 'hap',
    [switch] $Unsigned,
    [switch] $Test,
    [string[]] $TestPath = @('test'),
    [string] $PushService = ''
)

$ErrorActionPreference = 'Stop'
$flutter = Join-Path (Resolve-Path -LiteralPath $FlutterRoot).Path 'bin\flutter.bat'
$ide = (Resolve-Path -LiteralPath $DevEcoRoot).Path
$node = Join-Path $ide 'tools\node\node.exe'
$buildEnvironment = @{
    DEVECO_HOME = $ide
    DEVECO_SDK_HOME = Join-Path $ide 'sdk'
    JAVA_HOME = Join-Path $ide 'jbr'
    FLUTTER_WINDOWS = 'false'
    FLUTTER_LINUX = 'false'
    FLUTTER_MACOS = 'false'
    FLUTTER_SUPPRESS_ANALYTICS = 'true'
    DANXI_HARMONY_PACKAGES_READY = '1'
    DANXI_HARMONY_PROJECT_ROOT = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    Path = "$ide\tools\node;$ide\tools\ohpm\bin;$ide\tools\hvigor\bin;$ide\jbr\bin;$env:Path"
}
$previousEnvironment = @{}
foreach ($name in $buildEnvironment.Keys) {
    $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    [Environment]::SetEnvironmentVariable($name, $buildEnvironment[$name], 'Process')
}

function Invoke-Checked([string] $Executable, [string[]] $Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$([System.IO.Path]::GetFileName($Executable)) $($Arguments -join ' ') exited with code $LASTEXITCODE"
    }
}

Push-Location (Join-Path $PSScriptRoot '..')
$buildLock = $null
try {
    $stateDirectory = Join-Path (Get-Location) '.dart_tool'
    [IO.Directory]::CreateDirectory($stateDirectory) | Out-Null
    $lockPath = Join-Path $stateDirectory 'danxi_harmony_build.active'
    try {
        $buildLock = [IO.File]::Open($lockPath, 'CreateNew', 'Write', 'None')
    } catch [IO.IOException] {
        throw "Could not acquire the HarmonyOS build lock at $lockPath. $($_.Exception.Message)"
    }

    $root = (Get-Location).Path
    $project = Join-Path $stateDirectory 'harmony_project'
    Invoke-Checked $node @((Join-Path $PSScriptRoot 'prepare_harmony_project.cjs'), $root, $FlutterRoot)
    if ($Test) {
        $options = @('--no-version-check', 'test', '--no-pub', '--reporter', 'expanded') + $TestPath
    } else {
        $options = @('--no-version-check', 'build', $Package, "--$Mode", '--no-pub', '--target-platform', $TargetPlatform)
        $appMetadata = (Get-Content -LiteralPath 'ohos/AppScope/app.json5' -Raw | ConvertFrom-Json).app
        $options += "--build-name=$($appMetadata.versionName)", "--build-number=$($appMetadata.versionCode)"
        if ($Unsigned) { $options += '--no-codesign' }
        if ($PushService.Trim().Length -gt 0) {
            $options += "--dart-define=DANXI_HARMONY_PUSH_SERVICE=$($PushService.Trim())"
        }
    }
    Push-Location $project
    try {
        Invoke-Checked $flutter $options
        if (!$Test) {
            $output = Join-Path 'build\ohos' $Package
            $destination = Join-Path $root $output
            $artifacts = @(Get-ChildItem -File -LiteralPath $output -Filter "*.$Package")
            if ($artifacts.Count -eq 0) { throw "HarmonyOS build produced no .$Package file in $output." }
            [IO.Directory]::CreateDirectory($destination) | Out-Null
            $artifacts | ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination $destination -Force
            }
        }
    } finally {
        Pop-Location
    }
} finally {
    if ($null -ne $buildLock) {
        $buildLock.Dispose()
        [IO.File]::Delete($lockPath)
    }
    Pop-Location
    foreach ($name in $previousEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process')
    }
}
