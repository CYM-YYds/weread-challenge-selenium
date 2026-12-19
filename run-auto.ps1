<#
.SYNOPSIS
    WeRead Challenge - 自动执行脚本（用于任务计划程序）
.DESCRIPTION
    这个PowerShell脚本专门用于任务计划程序，确保每天只执行一次
.EXAMPLE
    PS> .\run-auto.ps1
.NOTES
    Author: WeRead Challenge Team
    用于Windows任务计划程序的自动执行
#>

# 将 PowerShell 命令的非终止错误提升为异常，交由下方日志捕获。
$ErrorActionPreference = "Stop"

# Code Runner/PowerShell 5.1 默认控制台编码可能与 UTF-8 输出不一致。
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# 在切换目录前初始化错误日志路径，确保启动阶段失败也尽量留有记录。
$scriptRoot = $PSScriptRoot
$dataDirectory = Join-Path $scriptRoot "data"
$errorLogPath = Join-Path $dataDirectory "auto-run-error.log"
$fallbackErrorLogPath = Join-Path $env:TEMP "weread-auto-run-error.log"

function Write-ErrorLog {
    param(
        [string]$Message,
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"
    $details = "[$timestamp][ERROR] $Message"
    if ($ErrorRecord) {
        $details += "`r`n  Exception: $($ErrorRecord.Exception.Message)"
        if ($ErrorRecord.InvocationInfo -and $ErrorRecord.InvocationInfo.ScriptLineNumber) {
            $details += "`r`n  Script: $($ErrorRecord.InvocationInfo.ScriptName):$($ErrorRecord.InvocationInfo.ScriptLineNumber)"
        }
        if ($ErrorRecord.ScriptStackTrace) {
            $details += "`r`n  Stack: $($ErrorRecord.ScriptStackTrace)"
        }
    }

    try {
        if (-not (Test-Path -LiteralPath $dataDirectory)) {
            New-Item -ItemType Directory -Path $dataDirectory -Force -ErrorAction Stop | Out-Null
        }
        Add-Content -LiteralPath $errorLogPath -Value $details -Encoding UTF8 -ErrorAction Stop
    } catch {
        try {
            Add-Content -LiteralPath $fallbackErrorLogPath -Value $details -Encoding UTF8 -ErrorAction Stop
        } catch {
            Write-Host "Failed to write WeRead error log: $details" -ForegroundColor Red
        }
    }
}

try {
    if (-not (Test-Path -LiteralPath $dataDirectory)) {
        New-Item -ItemType Directory -Path $dataDirectory -Force -ErrorAction Stop | Out-Null
    }
    Set-Location -Path $scriptRoot -ErrorAction Stop
} catch {
    Write-ErrorLog -Message "自动任务启动初始化失败" -ErrorRecord $_
    exit 1
}

# 创建日志函数
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logMessage = "[$timestamp][$Level] $Message"
    
    # ERROR 级别同时记入独立错误日志，便于快速筛查失败原因。
    if ($Level -eq "ERROR") {
        Write-ErrorLog -Message $Message
    }

    # 确保data目录存在
    if (-not (Test-Path "data")) {
        New-Item -ItemType Directory -Path "data" -ErrorAction Stop | Out-Null
    }
    
    # 写入日志文件
    Add-Content -Path "data\auto-run.log" -Value $logMessage -Encoding UTF8 -ErrorAction Stop
    
    # 同时输出到控制台（如果有的话）
    Write-Host $logMessage -ForegroundColor $(
        switch ($Level) {
            "ERROR" { "Red" }
            "WARN" { "Yellow" }
            "SUCCESS" { "Green" }
            default { "White" }
        }
    )
}

try {
    Write-Log "========== WeRead Challenge 自动执行开始 =========="
    
    # 检查今天是否已经执行过
    $today = Get-Date -Format "yyyy-MM-dd"
    $lastRunFile = "data\reading-success.json"
    
    if (Test-Path $lastRunFile) {
        $lastRunDate = $null
        try { $lastRunDate = (Get-Content $lastRunFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).date } catch { Write-Log "成功记录不可用，将重新执行阅读" "WARN" }
        if ($lastRunDate -eq $today) {
            Write-Log "今天已经执行过了，跳过执行" "WARN"
            Write-Log "上次执行日期: $lastRunDate"
            Write-Log "========== 自动执行结束（已跳过） =========="
            node scripts\report-reading-success.js data
            exit 0
        }
    }
    
    Write-Log "今天还未执行，准备开始执行"
    
    # 等待网络连接（最多等待5分钟）
    Write-Log "检查网络连接..."
    $maxWaitTime = 300 # 5分钟
    $waitTime = 0
    $networkReady = $false
    
    while ($waitTime -lt $maxWaitTime) {
        try {
            $ping = Test-Connection -ComputerName "8.8.8.8" -Count 1 -Quiet -ErrorAction SilentlyContinue
            if ($ping) {
                $networkReady = $true
                Write-Log "网络连接正常"
                break
            }
        } catch {
            # 忽略ping错误
        }
        
        Write-Log "等待网络连接... ($waitTime/$maxWaitTime 秒)"
        Start-Sleep -Seconds 30
        $waitTime += 30
    }
    
    if (-not $networkReady) {
        Write-Log "网络连接超时，但继续尝试执行" "WARN"
    }
    
    # 额外等待2分钟，确保系统完全启动
    Write-Log "等待系统完全启动（2分钟）..."
    Start-Sleep -Seconds 120
    
    # 检查必要文件
    if (-not (Test-Path "src\weread-challenge.js")) {
        Write-Log "主程序文件不存在: src\weread-challenge.js" "ERROR"
        exit 1
    }
    
    if (-not (Test-Path "package.json")) {
        Write-Log "package.json文件不存在" "ERROR"
        exit 1
    }
    
    # 检查Node.js
    try {
        $nodeVersion = node --version 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Log "Node.js版本: $nodeVersion"
        } else {
            Write-Log "Node.js未安装或不可用" "ERROR"
            exit 1
        }
    } catch {
        Write-Log "Node.js检查失败: $($_.Exception.Message)" "ERROR"
        exit 1
    }
    
    # 检查依赖
    if (-not (Test-Path "node_modules")) {
        Write-Log "依赖未安装，尝试安装..." "WARN"
        npm install
        if ($LASTEXITCODE -ne 0) {
            Write-Log "依赖安装失败" "ERROR"
            exit 1
        }
        Write-Log "依赖安装成功"
    }
    
    # 设置环境变量
    Write-Log "设置环境变量..."
    $env:WEREAD_DURATION = "5"
    $env:WEREAD_DATA_DIR = Join-Path $PSScriptRoot "data"
    # 固定阅读指定书籍，避免书架里的公众号文章触发验证。
    $env:WEREAD_SELECTION = "-1"
    $env:DEFAULT_BOOK_URL = "https://weread.qq.com/web/reader/24e32400813abbf82g011d29"
    $env:ENABLE_EMAIL = "true"
    # 云端监控负责13:00截止提醒，避免本地再发即时失败或成功邮件。
    $monitorConfigPath = Join-Path $PSScriptRoot "data\monitor.json"
    if (Test-Path -LiteralPath $monitorConfigPath) {
        $monitorConfig = Get-Content -LiteralPath $monitorConfigPath -Raw | ConvertFrom-Json
        if ($monitorConfig.enabled) { $env:ENABLE_EMAIL = "false" }
    }
    $env:EMAIL_SMTP = "smtp.whut.edu.cn"
    $env:EMAIL_PORT = "587"
    $env:EMAIL_USER = "322422@whut.edu.cn"
    $env:EMAIL_PASS = "Vm3Zgz6AtGJj9JFE"
    $env:EMAIL_FROM = "322422@whut.edu.cn"
    $env:EMAIL_TO = "322422@whut.edu.cn"
    
    # 创建data目录
    if (-not (Test-Path "data")) {
        New-Item -ItemType Directory -Path "data" | Out-Null
    }
    
    # 执行主程序
    Write-Log "开始执行WeRead Challenge..."
    Write-Log "配置: 阅读5分钟；固定书籍=$env:DEFAULT_BOOK_URL；本地邮件=$env:ENABLE_EMAIL，云端监控负责截止提醒"
    
    $startTime = Get-Date
    node src\weread-challenge.js
    $endTime = Get-Date
    $duration = ($endTime - $startTime).TotalMinutes
    
    if ($LASTEXITCODE -eq 0) {
        Write-Log "WeRead Challenge执行成功，耗时: $([math]::Round($duration, 2))分钟" "SUCCESS"
        
        # 记录今天已执行
        # 成功日期由阅读程序在实际完成后写入 reading-success.json
        Write-Log "已记录执行日期: $today"
        
    } else {
        Write-Log "WeRead Challenge执行失败，退出代码: $LASTEXITCODE" "ERROR"
        exit 1
    }
    
    Write-Log "========== WeRead Challenge 自动执行结束 =========="

} catch {
    Write-ErrorLog -Message "自动执行过程中发生未处理错误" -ErrorRecord $_
    try {
        Write-Log "自动执行过程中发生错误: $($_.Exception.Message)" "ERROR"
        Write-Log "错误位置: 第 $($_.InvocationInfo.ScriptLineNumber) 行" "ERROR"
        Write-Log "========== 自动执行异常结束 =========="
    } catch {
        Write-ErrorLog -Message "写入常规运行日志时再次失败" -ErrorRecord $_
    }
    exit 1
}
