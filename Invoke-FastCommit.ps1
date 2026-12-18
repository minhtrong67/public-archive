function Invoke-FastCommit {
    param(
        [Parameter(Position = 0)]
        [string]$Model = "qwen2.5-coder:1.5b",

        [Alias("s")]
        [switch]$Select
    )

    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8

    function Update-Step {
        param([int]$Percent, [string]$Status, [string]$LogText = "", [string]$Color = "Gray")
        Write-Progress -Activity "AI Fast Commit ($Model)" -Status $Status -PercentComplete $Percent
        if ($LogText) {
            Write-Host "  $LogText" -ForegroundColor $Color
        }
    }

    Write-Host ""
    Write-Host "🚀 AI FAST COMMIT" -ForegroundColor Cyan
    Write-Host "──────────────────────────────────────────────────" -ForegroundColor DarkGray

    # Bước 1: Kiểm tra Git Status (10%)
    Update-Step -Percent 10 -Status "[1/6] Đang kiểm tra trạng thái Git..."
    $gitStatus = @(git status --porcelain ./ 2>$null)
    if ($LASTEXITCODE -ne 0) {
        Write-Progress -Activity "AI Fast Commit ($Model)" -Completed
        Write-Host "  ✖ Thư mục hiện tại không phải là Git repository." -ForegroundColor Red
        Write-Host ""
        return
    }
    if ($gitStatus.Count -eq 0 -or [string]::IsNullOrWhiteSpace(($gitStatus -join ""))) {
        Write-Progress -Activity "AI Fast Commit ($Model)" -Completed
        Write-Host "  ✔ Thư mục làm việc sạch, không có thay đổi nào để commit." -ForegroundColor Yellow
        Write-Host ""
        return
    }
    Update-Step -Percent 15 -Status "[1/6] Kiểm tra hoàn tất" -LogText "✔ Phát hiện $($gitStatus.Count) mục thay đổi trong thư mục hiện tại." -Color Green

    $modelsPath = "D:\Ollama\models"
    $ollamaExe = "D:\Ollama\ollama.exe"
    $env:OLLAMA_MODELS = $modelsPath

    if ([Environment]::GetEnvironmentVariable("OLLAMA_MODELS", "User") -ne $modelsPath) {
        [Environment]::SetEnvironmentVariable("OLLAMA_MODELS", $modelsPath, "User")
    }

    try {
        # Bước 2: Khởi động Ollama ngầm (25%)
        if (-not (Get-Process "ollama*" -ErrorAction SilentlyContinue)) {
            Update-Step -Percent 25 -Status "[2/6] Đang khởi động Ollama server ngầm..." -LogText "⏳ Đang khởi động Ollama server ngầm..." -Color DarkGray
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $ollamaExe
            $psi.Arguments = "serve"
            $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
            $psi.CreateNoWindow = $true
            $psi.UseShellExecute = $false
            $psi.EnvironmentVariables["OLLAMA_MODELS"] = $modelsPath
            [System.Diagnostics.Process]::Start($psi) | Out-Null

            $maxWait = 20
            while ($maxWait -gt 0 -and -not (Test-NetConnection -ComputerName 127.0.0.1 -Port 11434 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
                Start-Sleep -Milliseconds 500
                $maxWait--
            }
        }
        Update-Step -Percent 35 -Status "[2/6] Ollama đã sẵn sàng" -LogText "✔ Ollama server đã sẵn sàng." -Color Green

        # Bước 3: Kiểm tra / Chọn Model (45%)
        Update-Step -Percent 45 -Status "[3/6] Đang kiểm tra model AI..."
        $installedModels = @(& $ollamaExe list | Select-Object -Skip 1 | ForEach-Object {
            if ($_ -match '^(\S+)\s+\S+\s+(\d+(?:\.\d+)?\s+[KMGTP]?B)') {
                [PSCustomObject]@{
                    Name = $matches[1]
                    Size = $matches[2]
                }
            }
        })

        if ($installedModels.Count -eq 0) {
            Write-Host "  ✖ Không tìm thấy model nào trong '$modelsPath'." -ForegroundColor Red
            return
        }

        if ($Select) {
            Write-Progress -Activity "AI Fast Commit ($Model)" -Completed
            Write-Host "`n  📦 Danh sách model hiện có:" -ForegroundColor Cyan
            for ($i = 0; $i -lt $installedModels.Count; $i++) {
                $m = $installedModels[$i]
                Write-Host "     [$($i + 1)] $($m.Name) " -NoNewline
                Write-Host "($($m.Size))" -ForegroundColor DarkGray
            }

            $choice = Read-Host "`n  👉 Chọn số thứ tự (Enter = $Model)"
            if ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $installedModels.Count) {
                $Model = $installedModels[[int]$choice - 1].Name
            }
        } elseif ($installedModels.Name -notcontains $Model) {
            Write-Host "  ✖ Lỗi: Model [$Model] không có sẵn trên ổ D." -ForegroundColor Red
            Write-Host "     Các model đang có: $($installedModels.Name -join ', ')" -ForegroundColor Yellow
            return
        }
        Update-Step -Percent 50 -Status "[3/6] Đã chọn model: $Model" -LogText "✔ Sử dụng model: $Model" -Color Green

        # Bước 4: Stage các thay đổi gọn gàng (65%)
        Update-Step -Percent 60 -Status "[4/6] Đang gom (stage) các file thay đổi..."
        $stagedFiles = @(git diff --cached --name-only)
        if ($stagedFiles.Count -eq 0) {
            git add ./ 2>&1 | Out-Null
            $stagedFiles = @(git diff --cached --name-only)
        }

        if ($stagedFiles.Count -eq 0) {
            Write-Host "  ✖ Không có thay đổi nào được stage để commit." -ForegroundColor Yellow
            return
        }
        Update-Step -Percent 65 -Status "[4/6] Đã stage $($stagedFiles.Count) file" -LogText "✔ Đã stage gọn $($stagedFiles.Count) file (git add ./)." -Color Green

        # Bước 5: Phân tích Diff & Sinh Commit Message (85%)
        Update-Step -Percent 75 -Status "[5/6] Đang phân tích code và tạo commit message..." -LogText "🤖 AI đang phân tích thay đổi và viết commit message..." -Color Cyan

        $allStats = git diff --cached --stat
        $filteredStats = $allStats | Where-Object { 
            $_ -notmatch '\.(lock|png|jpg|jpeg|svg|ico|webp|ttf|woff2?)\s' -and 
            $_ -notmatch '(package-lock\.json|pnpm-lock\.yaml|Cargo\.lock)' 
        }
        if (-not $filteredStats) { $filteredStats = $allStats }
        $stats = ($filteredStats | Select-Object -First 30) -join "`n"

        $diffCode = (git diff --cached --unified=1 -- . ':!*.lock' ':!*.png' ':!*.jpg' ':!*.jpeg' ':!*.svg' ':!*.ico' ':!*.webp' ':!*.ttf' ':!*.woff*' ':!package-lock.json' ':!pnpm-lock.yaml' ':!Cargo.lock' | Select-Object -First 100) -join "`n"

        $eFeat     = [char]::ConvertFromUtf32(0x2728)
        $eFix      = [char]::ConvertFromUtf32(0x1F41B)
        $eRefactor = [char]::ConvertFromUtf32(0x267B) + [char]0xFE0F
        $eStyle    = [char]::ConvertFromUtf32(0x1F484)
        $eDocs     = [char]::ConvertFromUtf32(0x1F4DD)
        $eChore    = [char]::ConvertFromUtf32(0x1F527)

        $prompt = @"
Generate a git commit message with a subject line and a bulleted body based on the changes below.

Rules:
1. Line 1 (Subject): <emoji> <type>: <imperative summary> (under 60 chars, no period).
2. Line 2: Must be completely blank.
3. Line 3+ (Body): 2 to 4 concise bullet points starting with "- " explaining the key changes.
4. Choose ONLY ONE prefix for Line 1 from:
   - $eFeat feat: (new feature)
   - $eFix fix: (bug fix)
   - $eRefactor refactor: (code restructuring)
   - $eStyle style: (UI, CSS, formatting)
   - $eDocs docs: (documentation, README)
   - $eChore chore: (config, dependencies, build)
5. Use imperative mood (e.g., "add", "fix", "update").
6. Output ONLY the commit message. No quotes, no markdown code blocks, no intro/outro text.

Example output:
$eFeat feat: add user authentication flow

- implement login and registration UI components
- add JWT token validation middleware
- update auth state management store

Diff stats:
$stats

Code changes:
$diffCode
"@

        $raw = & $ollamaExe run $Model $prompt | Out-String

        $msg = $raw.Trim()
        $msg = $msg -replace '(?s)^```[a-zA-Z]*\r?\n|\r?\n```$', ''
        $msg = $msg -replace '^["'']|["'']$', ''
        $msg = ($msg -replace "`r`n", "`n").Trim()

        if ([string]::IsNullOrWhiteSpace($msg)) {
            Write-Host "  ✖ Không nhận được phản hồi từ Ollama!" -ForegroundColor Red
            return
        }

        # Hoàn tất thanh tiến trình trước khi hiện khung xác nhận
        Update-Step -Percent 100 -Status "[6/6] Hoàn tất tạo gợi ý!"
        Start-Sleep -Milliseconds 200
        Write-Progress -Activity "AI Fast Commit ($Model)" -Completed

        # Bước 6: Hiển thị kết quả & Xác nhận
        Write-Host ""
        Write-Host "  📝 NỘI DUNG COMMIT ĐỀ XUẤT ($($stagedFiles.Count) files):" -ForegroundColor Cyan
        Write-Host "  ┌────────────────────────────────────────────────" -ForegroundColor DarkGray
        foreach ($line in ($msg -split "`n")) {
            Write-Host "  │ " -NoNewline -ForegroundColor DarkGray
            Write-Host $line -ForegroundColor Green
        }
        Write-Host "  └────────────────────────────────────────────────" -ForegroundColor DarkGray
        Write-Host ""
        
        $confirm = Read-Host "  👉 [Enter] Commit & Push  |  [c] Chỉ Commit  |  [n] Hủy"
        Write-Host ""

        if ($confirm -eq "" -or $confirm -eq "c") {
            Write-Progress -Activity "AI Fast Commit ($Model)" -Status "Đang thực hiện git commit..." -PercentComplete 50
            $commitOut = git commit -m "$msg" 2>&1
            if ($LASTEXITCODE -eq 0) {
                $shortHash = git rev-parse --short HEAD 2>$null
                Write-Host "  ✔ Đã commit thành công! (Mã: $shortHash)" -ForegroundColor Green
            } else {
                Write-Host "  ✖ Commit thất bại:" -ForegroundColor Red
                Write-Host "    $commitOut" -ForegroundColor DarkRed
                return
            }

            if ($confirm -eq "") {
                Write-Progress -Activity "AI Fast Commit ($Model)" -Status "Đang push lên remote..." -PercentComplete 85
                $pushOut = git push 2>&1
                if ($LASTEXITCODE -eq 0) {
                    $branch = git rev-parse --abbrev-ref HEAD 2>$null
                    Write-Host "  ✔ Đã push thành công lên nhánh [$branch]!" -ForegroundColor Green
                } else {
                    Write-Host "  ✖ Push thất bại:" -ForegroundColor Red
                    Write-Host "    $pushOut" -ForegroundColor DarkRed
                }
            }
            Write-Progress -Activity "AI Fast Commit ($Model)" -Completed
        } else {
            Write-Host "  ⚠ Đã hủy commit (các file vẫn đang được stage)." -ForegroundColor Yellow
        }
    }
    finally {
        Write-Progress -Activity "AI Fast Commit ($Model)" -Completed
        $ollamaProcs = Get-Process -Name "ollama*" -ErrorAction SilentlyContinue
        if ($ollamaProcs) {
            $ollamaProcs | Stop-Process -Force -ErrorAction SilentlyContinue
            Write-Host "  🧹 Đã dọn dẹp và tắt Ollama để giải phóng RAM." -ForegroundColor DarkGray
        }
        Write-Host "──────────────────────────────────────────────────" -ForegroundColor DarkGray
        Write-Host ""
    }
}
Set-Alias -Name aic -Value Invoke-FastCommit
