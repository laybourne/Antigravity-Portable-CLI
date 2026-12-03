[CmdletBinding()]
param(
    [switch]$Force,
    [string]$Proxy = "",
    [ValidateSet('All', 'Antigravity', 'Terminal')]
    [string]$Target = 'All'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$Host.UI.RawUI.WindowTitle = '一键事务性更新 (Antigravity & Windows Terminal)'

$projectRoot = Split-Path $PSScriptRoot -Parent
$appDir = Join-Path $projectRoot 'App'
$antigravityExe = Join-Path $appDir 'antigravity.exe'
if (-not (Test-Path -LiteralPath $antigravityExe)) {
    $antigravityExe = Join-Path $projectRoot 'antigravity.exe'
}
$terminalDir = Join-Path $projectRoot 'WindowsTerminal'
$backupRoot = Join-Path $projectRoot '.update-backup'
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$results = [System.Collections.Generic.List[string]]::new()

$antigravityRepository = 'google-antigravity/antigravity-cli'
$terminalRepository = 'microsoft/terminal'

function Remove-TempFolderSafe {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    for ($i = 0; $i -lt 3; $i++) {
        try {
            [System.GC]::Collect()
            [System.GC]::WaitForPendingFinalizers()
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            return
        } catch {
            Start-Sleep -Milliseconds 300
        }
    }
}

# 启动前清理历史可能遗留的临时目录
Get-ChildItem -Path $projectRoot -Filter '.update-temp-*' -ErrorAction SilentlyContinue | ForEach-Object {
    Remove-TempFolderSafe -Path $_.FullName
}

function Resolve-Proxy {
    param([string]$ExplicitProxy)
    if ($ExplicitProxy) { return $ExplicitProxy }
    if ($env:HTTP_PROXY) { return $env:HTTP_PROXY }
    if ($env:ALL_PROXY) { return $env:ALL_PROXY }
    $ports = @(7890, 1081, 1080, 3080, 4080)
    foreach ($p in $ports) {
        $tcp = New-Object Net.Sockets.TcpClient
        try {
            $ar = $tcp.BeginConnect('127.0.0.1', $p, $null, $null)
            if ($ar.AsyncWaitHandle.WaitOne(150)) {
                $tcp.EndConnect($ar)
                return "http://127.0.0.1:$p"
            }
        } catch {} finally { $tcp.Dispose() }
    }
    return $null
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "          Antigravity + Windows Terminal 一键更新           " -ForegroundColor Yellow
Write-Host "============================================================" -ForegroundColor Cyan

$resolvedProxy = Resolve-Proxy -ExplicitProxy $Proxy
if ($resolvedProxy) {
    Write-Host "[网络环境] 已连接本地代理加速: $resolvedProxy`n" -ForegroundColor DarkCyan
} else {
    Write-Host "[网络环境] 直连访问 GitHub`n" -ForegroundColor DarkGray
}

function Assert-PublisherSignature {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$PublisherPattern
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "文件不存在：$Path"
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid' -or
        -not $signature.SignerCertificate -or
        $signature.SignerCertificate.Subject -notmatch $PublisherPattern) {
        throw "数字签名验证失败：$Path（状态：$($signature.Status)）"
    }
}

function Invoke-DownloadFile {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [Parameter(Mandatory=$true)][string]$OutFile,
        [string]$ProxyUri
    )
    $curlArgs = @('-fL', '--connect-timeout', '20', '--retry', '2', '-A', 'agy-cli-updater')
    if ($ProxyUri) {
        $curlArgs += @('-x', $ProxyUri)
    }
    $curlArgs += @('-o', $OutFile, $Uri)

    $p = Start-Process -FilePath 'curl.exe' -ArgumentList $curlArgs -NoNewWindow -PassThru -Wait
    if ($p.ExitCode -ne 0) {
        throw "下载失败，curl 退出代码: $($p.ExitCode)。URL: $Uri"
    }
    if (!(Test-Path -LiteralPath $OutFile) -or (Get-Item -LiteralPath $OutFile).Length -lt 1024) {
        throw "下载文件损坏或为空: $OutFile"
    }
}

function Fetch-GitHubJson {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [string]$ProxyUri
    )
    $curlArgs = @('-sL', '--connect-timeout', '20', '-A', 'agy-cli-updater', '-H', 'Accept:application/vnd.github+json')
    if ($ProxyUri) {
        $curlArgs += @('-x', $ProxyUri)
    }
    $curlArgs += $Uri

    $output = & curl.exe @curlArgs
    if (!$output) {
        throw "未能从 GitHub 获取数据，请检查网络或代理连接。URL: $Uri"
    }
    return ($output | ConvertFrom-Json)
}

function Update-Antigravity {
    Write-Host "[1/2] Antigravity CLI" -ForegroundColor Cyan

    $running = @(Get-Process -Name 'antigravity' -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Path -like "$projectRoot*" } catch { $false }
    })
    if ($running.Count -gt 0) {
        throw "检测到 Antigravity 正在运行中，请先退出 Antigravity 再执行更新！"
    }

    if (Test-Path -LiteralPath $antigravityExe) {
        Assert-PublisherSignature -Path $antigravityExe -PublisherPattern 'O=Google LLC'
    }

    $before = if (Test-Path -LiteralPath $antigravityExe) {
        ((& $antigravityExe --version) | Select-Object -First 1).ToString().Trim()
    } else { '未安装' }

    $releases = Fetch-GitHubJson -Uri "https://api.github.com/repos/$antigravityRepository/releases?per_page=15" -ProxyUri $resolvedProxy
    $stableRelease = $releases | Where-Object {
        -not $_.prerelease -and
        -not $_.draft
    } | Select-Object -First 1

    if (!$stableRelease) {
        throw "未能在 GitHub 上找到 $antigravityRepository 的稳定版 Release。"
    }

    $targetVersion = $stableRelease.tag_name.TrimStart('v')
    Write-Host "  - 本地版本: $before"
    Write-Host "  - 远程最新: $targetVersion"

    $asset = $stableRelease.assets | Where-Object { $_.name -match '^agy_cli_windows_x64\.zip$' } | Select-Object -First 1
    if (!$asset) {
        throw "在 Release $($stableRelease.tag_name) 中未找到 agy_cli_windows_x64.zip 安装包！"
    }

    if (-not $Force -and ($before -eq $targetVersion)) {
        Write-Host "  -> 状态: 已是最新稳定版，无需更新`n" -ForegroundColor Green
        $results.Add("Antigravity: $before (最新)")
        return
    }

    Write-Host "  -> 正在下载更新包并执行原子更新..." -ForegroundColor Yellow
    $tempDir = Join-Path $projectRoot (".update-temp-antigravity-" + [guid]::NewGuid().ToString('N'))
    $zipFile = Join-Path $tempDir $asset.name
    $extractDir = Join-Path $tempDir 'extracted'
    $backupFile = Join-Path $backupRoot "antigravity-$timestamp.exe"
    $replaced = $false

    try {
        New-Item -ItemType Directory -Path $tempDir, $extractDir, $backupRoot -Force | Out-Null
        Invoke-DownloadFile -Uri $asset.browser_download_url -OutFile $zipFile -ProxyUri $resolvedProxy
        Expand-Archive -LiteralPath $zipFile -DestinationPath $extractDir -Force

        $downloadedExe = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter 'antigravity.exe' | Select-Object -First 1
        if (!$downloadedExe) { throw "下载包中缺少 antigravity.exe！" }

        Assert-PublisherSignature -Path $downloadedExe.FullName -PublisherPattern 'O=Google LLC'
        $downloadedVersion = ((& $downloadedExe.FullName --version) | Select-Object -First 1).ToString().Trim()
        if ($downloadedVersion -ne $targetVersion) {
            throw "下载包版本为 $downloadedVersion，与 Release 版本 $targetVersion 不一致。"
        }

        if (Test-Path -LiteralPath $antigravityExe) {
            Copy-Item -LiteralPath $antigravityExe -Destination $backupFile -Force
        }
        Copy-Item -LiteralPath $downloadedExe.FullName -Destination $antigravityExe -Force
        $replaced = $true

        Assert-PublisherSignature -Path $antigravityExe -PublisherPattern 'O=Google LLC'
        $after = ((& $antigravityExe --version) | Select-Object -First 1).ToString().Trim()
        if ($after -ne $targetVersion) {
            throw "替换后的版本为 $after，与 Release 版本 $targetVersion 不一致。"
        }

        Write-Host "  -> 成功更新至: $after`n" -ForegroundColor Green
        $results.Add("Antigravity: $before -> $after")
    } catch {
        Write-Host "  -> 更新异常: $($_.Exception.Message)" -ForegroundColor Red
        if ($replaced -and (Test-Path -LiteralPath $backupFile)) {
            Write-Host "  -> 正在回滚至旧版本..." -ForegroundColor Yellow
            try {
                Copy-Item -LiteralPath $backupFile -Destination $antigravityExe -Force
                Write-Host "  -> 已成功恢复旧版本。`n" -ForegroundColor Green
            } catch {
                Write-Host "  -> 回滚失败: $($_.Exception.Message)`n" -ForegroundColor Red
            }
        }
        throw
    } finally {
        Remove-TempFolderSafe -Path $tempDir
    }
}

function Update-WindowsTerminal {
    Write-Host "[2/2] Windows Terminal" -ForegroundColor Cyan

    $terminalExe = Join-Path $terminalDir 'WindowsTerminal.exe'
    $markerFile = Join-Path $terminalDir '.release-tag'

    $running = @(Get-Process -Name 'WindowsTerminal' -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Path -like "$projectRoot*" } catch { $false }
    })
    if ($running.Count -gt 0) {
        throw "检测到 Windows Terminal 正在运行中，请先关闭终端窗口再执行更新！"
    }

    if (Test-Path -LiteralPath $terminalExe) {
        Assert-PublisherSignature -Path $terminalExe -PublisherPattern 'O=Microsoft Corporation'
    }

    $currentTag = if (Test-Path -LiteralPath $markerFile) { (Get-Content -LiteralPath $markerFile -Raw).Trim() } else { '' }
    $currentProductVersion = if (Test-Path -LiteralPath $terminalExe) { (Get-Item -LiteralPath $terminalExe).VersionInfo.ProductVersion } else { '未知' }

    $releases = Fetch-GitHubJson -Uri "https://api.github.com/repos/$terminalRepository/releases?per_page=15" -ProxyUri $resolvedProxy
    $stableRelease = $releases | Where-Object {
        -not $_.prerelease -and
        $_.tag_name -notmatch 'Preview' -and
        $_.name -notmatch 'Preview'
    } | Select-Object -First 1

    if (!$stableRelease) {
        throw "未能在 GitHub 上找到非 Preview 稳定版的 Windows Terminal Release。"
    }

    $targetTag = $stableRelease.tag_name
    $displayLocal = if ($currentTag) { $currentTag } else { $currentProductVersion }
    Write-Host "  - 本地版本: $displayLocal"
    Write-Host "  - 远程最新: $targetTag"

    $asset = $stableRelease.assets | Where-Object { $_.name -match '^Microsoft\.WindowsTerminal_[0-9.]+_x64\.zip$' } | Select-Object -First 1
    if (!$asset) {
        throw "在 Release $targetTag 中未找到 Microsoft.WindowsTerminal_*_x64.zip 安装包！"
    }

    if (-not $Force -and ($currentTag -eq $targetTag)) {
        Write-Host "  -> 状态: 已是最新稳定版，无需更新`n" -ForegroundColor Green
        $results.Add("Windows Terminal: $displayLocal (最新)")
        return
    }

    Write-Host "  -> 正在下载更新包并执行原子更新..." -ForegroundColor Yellow
    $tempDir = Join-Path $projectRoot (".update-temp-wt-" + [guid]::NewGuid().ToString('N'))
    $zipFile = Join-Path $tempDir $asset.name
    $extractDir = Join-Path $tempDir 'extracted'
    $backupDir = Join-Path $backupRoot "WindowsTerminal-$timestamp"
    $movedOld = $false

    try {
        New-Item -ItemType Directory -Path $tempDir, $extractDir, $backupRoot -Force | Out-Null
        Invoke-DownloadFile -Uri $asset.browser_download_url -OutFile $zipFile -ProxyUri $resolvedProxy
        Expand-Archive -LiteralPath $zipFile -DestinationPath $extractDir -Force

        $downloadedExe = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter 'WindowsTerminal.exe' | Select-Object -First 1
        if (!$downloadedExe) {
            throw "解压包中未找到 WindowsTerminal.exe！"
        }
        $payloadDir = $downloadedExe.Directory.FullName

        if (Test-Path -LiteralPath $terminalDir) {
            Move-Item -LiteralPath $terminalDir -Destination $backupDir -Force
            $movedOld = $true
        }

        Move-Item -LiteralPath $payloadDir -Destination $terminalDir -Force

        $portableMarker = Join-Path $terminalDir '.portable'
        if (!(Test-Path -LiteralPath $portableMarker)) {
            New-Item -ItemType File -Path $portableMarker -Force | Out-Null
        }
        $settingsDir = Join-Path $backupDir 'settings'
        if (Test-Path -LiteralPath $settingsDir) {
            Copy-Item -LiteralPath $settingsDir -Destination $terminalDir -Recurse -Force
        }
        Set-Content -LiteralPath (Join-Path $terminalDir '.release-tag') -Value $targetTag -Encoding ASCII

        $newTerminalExe = Join-Path $terminalDir 'WindowsTerminal.exe'
        if (!(Test-Path -LiteralPath $newTerminalExe)) {
            throw "部署后未检测到 WindowsTerminal.exe，触发自动回滚！"
        }
        Assert-PublisherSignature -Path $newTerminalExe -PublisherPattern 'O=Microsoft Corporation'

        Write-Host "  -> 成功更新至: $targetTag`n" -ForegroundColor Green
        $results.Add("Windows Terminal: $displayLocal -> $targetTag")
    } catch {
        Write-Host "  -> 更新异常: $($_.Exception.Message)" -ForegroundColor Red
        if ($movedOld -and (Test-Path -LiteralPath $backupDir)) {
            Write-Host "  -> 正在回滚至旧版本..." -ForegroundColor Yellow
            try {
                if (Test-Path -LiteralPath $terminalDir) {
                    Remove-Item -LiteralPath $terminalDir -Recurse -Force -ErrorAction SilentlyContinue
                }
                Move-Item -LiteralPath $backupDir -Destination $terminalDir -Force
                Write-Host "  -> 已成功恢复原有版本。`n" -ForegroundColor Green
            } catch {
                Write-Host "  -> 回滚失败: $($_.Exception.Message)`n" -ForegroundColor Red
            }
        }
        throw
    } finally {
        Remove-TempFolderSafe -Path $tempDir
    }
}

$anyFailed = $false
try {
    if ($Target -in @('All', 'Antigravity')) {
        try { Update-Antigravity } catch { $anyFailed = $true }
    }
    if ($Target -in @('All', 'Terminal')) {
        try { Update-WindowsTerminal } catch { $anyFailed = $true }
    }
} catch {
    $anyFailed = $true
    Write-Host $_.Exception.Message -ForegroundColor Red
}

Write-Host "============================================================" -ForegroundColor Cyan
if ($anyFailed) {
    Write-Host "[提示] 更新未能完全执行成功，已安全回滚至初始状态。" -ForegroundColor Red
    exit 1
} else {
    Write-Host "[完成] 检查与更新已顺利完成，所有组件均处于就绪状态。" -ForegroundColor Green
    exit 0
}


