@echo off
setlocal
set "ASTERIA_SELF=%~f0"
set "ASTERIA_ACTION=%~1"
set "PSModulePath="
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create(([IO.File]::ReadAllText($env:ASTERIA_SELF, [Text.Encoding]::UTF8) -replace '(?s)^.*?\r?\n#PS-BEGIN\r?\n', '')))"
exit /b %errorlevel%
#PS-BEGIN
# ここから下は PowerShell。上の 7 行がこのファイル自身を読み、この部分だけを実行する。
#
#   Asteria          今の状態を表示し、CPU か GPU かを選ぶ
#   Asteria cpu      軽量(CPU)に切り替える。GPU のメモリを使わない(unload でも同じ)
#   Asteria gpu      高精度(GPU)に切り替える(load でも同じ)
#   Asteria status   今の状態だけを表示する
#
# 設定画面の「AI モデル」と同じ設定を変える。サインインし直しても続く。
# このフォークの版(設定に「AI モデル」がある版)が必要。
# 保存するときは UTF-8(BOM なし)・改行 CRLF のままにすること。

$ErrorActionPreference = 'Stop'

$action = "$env:ASTERIA_ACTION".ToLowerInvariant()
# 起動する変換サーバーに引き継がないように消しておく。
Remove-Item Env:ASTERIA_SELF, Env:ASTERIA_ACTION -ErrorAction SilentlyContinue

# インストール先を、ログイン時の自動起動の登録から調べる。
function Get-AsteriaDir {
    $keys = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    )
    foreach ($key in $keys) {
        $item = Get-ItemProperty -Path $key -Name 'Asteria' -ErrorAction SilentlyContinue
        if ($item -and $item.Asteria -match '^"([^"]+)\\mozc_broker\.exe"') {
            return $Matches[1]
        }
    }
    throw 'Asteria のインストール先が見つかりません。'
}

# Asteria の変換サーバーだけを返す(素の Mozc も同じ mozc_server.exe という名前なので、場所で見分ける)。
function Get-AsteriaServer {
    $exe = Join-Path $dir 'mozc_server.exe'
    Get-Process -Name 'mozc_server' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }
}

# Asteria が書き出す状態ファイルを読む。今のサーバーのものでなければ空を返す。
function Get-AsteriaStatus {
    $status = @{}
    $server = @(Get-AsteriaServer)
    if ($server.Count -eq 0) { return $status }

    $root = Join-Path $env:USERPROFILE 'AppData\LocalLow\Asteria'
    $file = 'kotori_ai_status.txt', 'asteria_ai_status.txt' |
        ForEach-Object { Join-Path $root $_ } |
        Where-Object { Test-Path $_ } |
        Get-Item |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $file) { return $status }

    foreach ($line in Get-Content -Path $file.FullName -Encoding UTF8 -ErrorAction SilentlyContinue) {
        $name, $value = $line -split '=', 2
        if ($name) { $status[$name] = $value }
    }
    if ($status['pid'] -ne "$($server[0].Id)") { return @{} }
    $status
}

# GPU のメモリの使用量(ほかのアプリの分も含む)。NVIDIA 以外では何も出さない。
function Get-VramText {
    if (-not (Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue)) { return '' }
    try {
        $row = @(nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader,nounits)[0]
        $used, $total = $row -split ',\s*'
        return ' / VRAM 全体 {0:N1} / {1:N1} GB 使用中' -f ([double]$used / 1024), ([double]$total / 1024)
    } catch {
        return ''
    }
}

# Asteria の変換サーバーだけが使っている GPU 専用メモリの量。
function Get-AsteriaVramText {
    $server = @(Get-AsteriaServer)
    if ($server.Count -eq 0) { return '' }
    try {
        $rows = @(Get-CimInstance Win32_PerfRawData_GPUPerformanceCounters_GPUProcessMemory -Filter "Name LIKE 'pid[_]$($server[0].Id)[_]%'" -ErrorAction Stop)
        $sum = ($rows | Measure-Object -Property DedicatedUsage -Sum).Sum
        return ' / Asteria の VRAM {0:N0} MB' -f ([double]$sum / 1MB)
    } catch {
        return ''
    }
}

function Show-AsteriaStatus {
    $status = Get-AsteriaStatus
    if (@(Get-AsteriaServer).Count -eq 0) {
        $text = '変換サーバーは停止中'
    } elseif ($status.Count -eq 0 -or $status['state'] -eq 'loading') {
        $text = '準備中(状態をまだ確認できません)'
    } elseif ($status['state'] -eq 'error') {
        $text = "AI を起動できていません($($status['message']))"
    } elseif ($status['device'] -eq 'CPU') {
        $text = '軽量(CPU。GPU を使っていません)'
    } else {
        $text = "高精度($($status['device']))"
    }
    # 「AI 変換を使う」がオフでも、先に載せたモデルは GPU に残ることがある。
    if ($status['state'] -eq 'off') { $text += ' ※設定で AI 変換がオフ' }
    Write-Host ('  現在: ' + $text + (Get-AsteriaVramText) + (Get-VramText))
}

# 設定の「AI モデル」を書き換え、変換サーバーを起動し直す。狙いどおりの機器で動いたら $true を返す。
function Set-AsteriaModel([bool]$UseGpu) {
    # 本家の版で CPU に固定するための環境変数。残っていると、設定より優先されて GPU で動かない。
    Remove-Item Env:KOTORI_LM_DEVICE -ErrorAction SilentlyContinue
    $mode = if ($UseGpu) { 'ai_model_accurate' } else { 'ai_model_light' }
    $tool = Start-Process -FilePath (Join-Path $dir 'mozc_tool.exe') -ArgumentList "--mode=$mode" -PassThru
    # Start-Process -Wait は、mozc_tool が起動し直した変換サーバーの終了まで待ってしまう。mozc_tool だけを待つ。
    $null = $tool.Handle
    if (-not $tool.WaitForExit(30000)) { throw 'AI モデルの切り替えが 30 秒たっても終わりません。Asteria status で確かめてください。' }
    if ($tool.ExitCode -ne 0) {
        throw 'AI モデルを切り替えられませんでした。入っている Asteria が、このフォークの版か確かめてください。'
    }
    if ([Environment]::GetEnvironmentVariable('KOTORI_LM_DEVICE', 'User')) {
        [Environment]::SetEnvironmentVariable('KOTORI_LM_DEVICE', $null, 'User')
        Write-Host '  ユーザー環境変数 KOTORI_LM_DEVICE を消しました(設定の「AI モデル」に置き換わりました)。'
    }

    for ($i = 0; $i -lt 40; $i++) {
        $status = Get-AsteriaStatus
        if ($status.Count -gt 0 -and $status['state'] -ne 'loading') {
            return (($status['device'] -ne 'CPU') -eq $UseGpu)
        }
        Start-Sleep -Milliseconds 500
    }
    $false
}

function Test-Elevated {
    $uac = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name EnableLUA -ErrorAction SilentlyContinue
    if ($uac -and $uac.EnableLUA -eq 0) { return $false }
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

try {
    $dir = Get-AsteriaDir

    if ($action -eq '') {
        Write-Host ''
        Write-Host 'Asteria AI モデル'
        Show-AsteriaStatus
        Write-Host ''
        Write-Host '  [1] 高精度(GPU)  GPU のメモリを約 2 GB 使う'
        Write-Host '  [2] 軽量(CPU)    GPU のメモリを使わない'
        Write-Host '  [Enter] 何もしない'
        Write-Host ''
        # 日本語入力がオンのまま全角で打っても受け付ける。
        $answer = "$(Read-Host '番号')".Normalize([Text.NormalizationForm]::FormKC).Trim()
        switch ($answer) {
            '1' { $action = 'gpu' }
            '2' { $action = 'cpu' }
            ''  { exit 0 }
            default { throw '1 か 2 を入力してください。' }
        }
    }

    switch ($action) {
        'status' { Show-AsteriaStatus; exit 0 }
        'load'   { $useGpu = $true }
        'unload' { $useGpu = $false }
        'gpu'    { $useGpu = $true }
        'cpu'    { $useGpu = $false }
        default  { throw '使い方: Asteria [cpu | gpu | status]' }
    }

    # 管理者のまま起動すると、日本語入力の部品も管理者で動いてしまう。
    if (Test-Elevated) { throw '管理者ではない、通常のターミナルで実行してください。' }

    Write-Host ''
    Write-Host '切り替えています。終わるまで文字を打たないでください...'
    $ok = Set-AsteriaModel $useGpu
    Show-AsteriaStatus
    if (-not $ok) { throw '切り替えを確認できませんでした。少し待って Asteria status で確かめてください。' }
    Write-Host '  切り替えました。モデルの読み込みはあと数秒続くことがあります。' -ForegroundColor Green
    exit 0
} catch {
    Write-Host ('  ' + $_.Exception.Message) -ForegroundColor Yellow
    exit 1
}
