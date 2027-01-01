# 用 SwiftPM 解析实际部署目标，Windows 不需要安装 Apple SDK。
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$paths = @("Packages/NeuralEngine", "Packages/StorageCore", "Packages/ExperimentCore",
           "Packages/ResearchCore", "Packages/BlackBoxApplication", "Tests/Integration")
foreach ($path in $paths) {
    $json = swift package --package-path (Join-Path $root $path) dump-package
    if ($LASTEXITCODE -ne 0) { throw "$path 清单解析失败" }
    $manifest = $json | ConvertFrom-Json
    $mac = @($manifest.platforms | Where-Object { $_.platformName -eq "macos" })
    $ios = @($manifest.platforms | Where-Object { $_.platformName -eq "ios" })
    if ($mac.Count -ne 1 -or $mac[0].version -ne "13.0" -or
        $ios.Count -ne 1 -or $ios[0].version -ne "16.0") {
        throw "$path 的最低系统版本不一致"
    }
    Write-Output "$path  macOS $($mac[0].version)  iOS $($ios[0].version)"
}
