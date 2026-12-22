function ghlog {
    param(
        [Parameter(Position = 0)]
        [string]$Repo,
        [int]$Count = 10,
        [string]$Branch = ""
    )

    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8

    if (-not $Repo) {
        if (Test-Path .git) {
            $Repo = "{owner}/{repo}"
        } else {
            Write-Host "Đang lấy danh sách repo gần đây của bạn..." -ForegroundColor Cyan
            $repos = gh repo list --limit 10 --json nameWithOwner -q '.[].nameWithOwner'
            for ($i = 0; $i -lt $repos.Count; $i++) {
                Write-Host "[$($i+1)] $($repos[$i])" -ForegroundColor Yellow
            }
            $choice = Read-Host "Chọn số thứ tự repo (1-$($repos.Count))"
            if ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $repos.Count) {
                $Repo = $repos[[int]$choice - 1]
            } else {
                return
            }
        }
    }
    elseif ($Repo -notmatch "/") {
        $owner = gh api user -q .login
        $Repo = "$owner/$Repo"
    }

    Write-Host "`n--- $Count commit gần nhất của $Repo ---" -ForegroundColor Green
    $endpoint = "repos/$Repo/commits?per_page=$Count"
    if ($Branch) { $endpoint += "&sha=$Branch" }

    gh api $endpoint --jq '.[] | "\(.sha[0:7]) | \(.commit.author.date[0:10]) | \(.commit.message | split("\n")[0])"'
}

function prompt {
    $host.UI.RawUI.WindowTitle = "PowerShell"
    "PS $($executionContext.SessionState.Path.CurrentLocation)$('>' * ($nestedPromptLevel + 1)) "
}

function gcp {
    param(
        [switch]$zip
    )

    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8

    Write-Host "`n🚀 Copilot Commit" -ForegroundColor Cyan

    # Bước 1: Kiểm tra thay đổi, loại trừ *.exe, *.msix và xử lý cờ --zip
    $allChanged = @(git status --porcelain 2>$null | ForEach-Object {
        $line = $_.Substring(3).Trim('"')
        if ($line -match ' -> ') { ($line -split ' -> ')[1] } else { $line }
    })

    $ignoredBinaries = @($allChanged | Where-Object { $_ -match '\.(exe|msix)$' })
    $zipFiles = @($allChanged | Where-Object { $_ -match '\.zip$' })

    if ($ignoredBinaries.Count -gt 0) {
        Write-Host "  ⏭️ Bỏ qua $($ignoredBinaries.Count) file (.exe/.msix)" -ForegroundColor DarkGray
    }

    if ($zipFiles.Count -gt 0 -and -not $zip) {
        Write-Host "  ⚠️ Bỏ qua $($zipFiles.Count) file .zip (dùng 'gcp --zip' để đẩy kèm)" -ForegroundColor Yellow
    }

    git reset 2>$null | Out-Null

    $addArgs = @("add", "--all", "--", ".", ":!*.exe", ":!*.msix")
    if (-not $zip) {
        $addArgs += ":!*.zip"
    }
    & git @addArgs 2>$null

    $stagedEntries = @(git diff --cached --name-status 2>$null)
    if ($stagedEntries.Count -eq 0) {
        Write-Host "  ⚠️ Không có file hợp lệ để commit.`n" -ForegroundColor Yellow
        return
    }

    $shortStat = git diff --cached --shortstat 2>$null
    $statLabel = if ($shortStat) { " ($($shortStat.Trim()))" } else { "" }
    Write-Host "  ✔ Đã stage $($stagedEntries.Count) file$statLabel" -ForegroundColor DarkGray

    $maxShow = 8
    $stagedEntries | Select-Object -First $maxShow | ForEach-Object {
        $parts = $_ -split "`t", 2
        $status = $parts[0].Substring(0, 1)
        $filePath = $parts[1]

        switch ($status) {
            "A" { $icon = "+"; $color = "Green" }
            "D" { $icon = "-"; $color = "Red" }
            "R" { $icon = "»"; $color = "Cyan" }
            default { $icon = "~"; $color = "Yellow" }
        }
        Write-Host "    $icon " -NoNewline -ForegroundColor $color
        Write-Host $filePath -ForegroundColor Gray
    }

    if ($stagedEntries.Count -gt $maxShow) {
        Write-Host "    ... và $($stagedEntries.Count - $maxShow) file khác" -ForegroundColor DarkGray
    }

    # Bước 2: Thu thập thống kê & diff
    $stats = (git diff --cached --stat 2>$null | Where-Object {
        $_ -notmatch '\.(lock|png|jpg|jpeg|svg|ico|webp|ttf|woff2?)\s' -and $_ -notmatch '(package-lock\.json|pnpm-lock\.yaml|Cargo\.lock)'
    } | Select-Object -First 30) -join "`n"

    $codeDiff = (git diff --cached --unified=1 -- . ':!*.lock' ':!*.zip' ':!*.png' ':!*.jpg' ':!*.jpeg' ':!*.svg' ':!*.ico' ':!*.webp' ':!*.ttf' ':!*.woff*' ':!package-lock.json' ':!pnpm-lock.yaml' ':!Cargo.lock' 2>$null | Select-Object -First 120) -join "`n"

    $prompt = @"
Generate a clean, standard Git commit message based on the changes below.

Strict Rules:
1. Line 1 (Subject): <gitmoji> <type>(<optional-scope>): <imperative summary> (under 60 chars, lowercase, no period).
   Allowed types & gitmojis:
   - ✨ feat: new feature
   - 🐛 fix: bug fix
   - ♻️ refactor: code restructuring
   - 💄 style: UI, CSS, formatting
   - 📝 docs: documentation
   - 📦 chore: archive, zip, assets, build
   - 🔧 chore: config, dependencies
2. Line 2: Must be completely blank.
3. Line 3+ (Body): 2 to 4 concise bullet points starting with "- " summarizing the key changes.
4. Output ONLY the raw commit message. Do NOT include markdown code blocks (``````), quotes, or conversational text.

Diff stats:
$stats

Code snippet:
$codeDiff
"@

    $needGenerate = $true
    $msg = ""

    while ($true) {
        if ($needGenerate) {
            Write-Host "  🤖 Đang tạo commit message..." -ForegroundColor DarkGray

            $promptFile = [System.IO.Path]::GetTempFileName()
            Set-Content -Path $promptFile -Value $prompt -Encoding UTF8

            try {
                $rawMsg = (Get-Content -Path $promptFile -Raw -Encoding UTF8 | copilot -s 2>$null) | Out-String
            } finally {
                Remove-Item $promptFile -ErrorAction SilentlyContinue
            }

            if ([string]::IsNullOrWhiteSpace($rawMsg)) {
                Write-Host "  ❌ Không nhận được phản hồi từ Copilot CLI.`n" -ForegroundColor Red
                return
            }

            $msg = $rawMsg.Trim()
            $msg = $msg -replace '(?s)^```[a-zA-Z]*\r?\n|\r?\n```$', ''
            $msg = $msg -replace '^["'']|["'']$', ''
            $msg = ($msg -replace "`r`n", "`n").Trim()

            if ([string]::IsNullOrWhiteSpace($msg)) {
                Write-Host "  ❌ Không nhận được phản hồi từ Copilot CLI.`n" -ForegroundColor Red
                return
            }
            $needGenerate = $false
        }

        Write-Host ""
        $msg -split "`n" | ForEach-Object {
            Write-Host "  ▎ " -NoNewline -ForegroundColor Cyan
            Write-Host $_ -ForegroundColor Green
        }

        $confirm = Read-Host "`n👉 [Enter] Commit & Push | [c] Commit | [r] Tạo lại | [e] Sửa | [n] Hủy"

        if ($confirm -eq "") {
            Write-Host "⏳ Đang Commit & Push..." -ForegroundColor Cyan
            git commit -m "$msg" --quiet
            $pushOut = git push 2>&1
            if ($LASTEXITCODE -eq 0) {
                $branchInfo = ($pushOut | Select-String '->').ToString().Trim()
                Write-Host "✅ Hoàn tất! ($branchInfo)`n" -ForegroundColor Green
            } else {
                Write-Host "❌ Lỗi khi Push:`n$pushOut`n" -ForegroundColor Red
            }
            break
        }
        elseif ($confirm -eq "c") {
            git commit -m "$msg" --quiet
            Write-Host "✅ Đã Commit (chưa Push)!`n" -ForegroundColor Green
            break
        }
        elseif ($confirm -eq "r") {
            $needGenerate = $true
        }
        elseif ($confirm -eq "e") {
            $tmpFile = [System.IO.Path]::GetTempFileName()
            Set-Content -Path $tmpFile -Value $msg -Encoding UTF8
            Start-Process notepad.exe -ArgumentList $tmpFile -Wait
            $msg = (Get-Content -Path $tmpFile -Raw -Encoding UTF8).Trim()
            Remove-Item $tmpFile -ErrorAction SilentlyContinue
        }
        else {
            git reset 2>$null | Out-Null
            Write-Host "🚫 Đã hủy và unstage.`n" -ForegroundColor Yellow
            break
        }
    }
}

function ghl {
    param(
        [int]$Limit = 30
    )

    $e = [char]27
    $reset   = "$e[0m"
    $bold    = "$e[1m"
    $dim     = "$e[90m"
    $cyan    = "$e[96m"
    $yellow  = "$e[93m"
    $magenta = "$e[95m"
    $red     = "$e[91m"

    $fields = "name,description,visibility,isFork,primaryLanguage,stargazerCount,pushedAt,updatedAt"
    $repos = @(gh repo list --limit $Limit --json $fields | ConvertFrom-Json)
    if ($repos.Count -eq 0) { return }

    $width = [Math]::Max(80, $Host.UI.RawUI.WindowSize.Width)
    $wIdx  = [Math]::Max(2, $repos.Count.ToString().Length)
    $wRepo = 28
    $wLang = 13
    $wStar = 6
    $wUpd  = 9
    $wDesc = [Math]::Max(20, $width - ($wIdx + $wRepo + $wLang + $wStar + $wUpd + 14))

    Write-Host ""
    Write-Host ("  {0}{1,$wIdx}  {2,-$wRepo}  {3,-$wLang}  {4,-$wStar}  {5,-$wUpd}  {6}{7}" -f $bold, "#", "REPOSITORY", "LANG", "STAR", "PUSHED", "DESCRIPTION", $reset)
    Write-Host ("  $dim" + ("─" * ($width - 4)) + "$reset")

    for ($i = 0; $i -lt $repos.Count; $i++) {
        $r = $repos[$i]
        $idxCol = "$dim$($($i + 1).ToString().PadLeft($wIdx))$reset"

        $tag = ""
        $tagLen = 0
        if ($r.isFork) { $tag = " $yellow[fork]$reset"; $tagLen = 7 }
        elseif ($r.visibility -eq "PRIVATE") { $tag = " $red[priv]$reset"; $tagLen = 7 }

        $nameRaw = $r.name
        if (($nameRaw.Length + $tagLen) -gt $wRepo) {
            $nameRaw = $nameRaw.Substring(0, $wRepo - 1 - $tagLen) + "…"
        }
        $padRepo = " " * ($wRepo - $nameRaw.Length - $tagLen)
        $repoCol = "$bold$cyan$nameRaw$reset$tag$padRepo"

        $langRaw = if ($r.primaryLanguage) { $r.primaryLanguage.name } else { "-" }
        if ($langRaw.Length -gt $wLang) { $langRaw = $langRaw.Substring(0, $wLang - 1) + "…" }
        $langCol = "$magenta$($langRaw.PadRight($wLang))$reset"

        $starCol = if ($r.stargazerCount -gt 0) {
            "$yellow★ $($r.stargazerCount.ToString().PadRight($wStar - 2))$reset"
        } else {
            "$dim· 0$($(" " * ($wStar - 3)))$reset"
        }

        $targetDate = if ($r.pushedAt) { [DateTime]$r.pushedAt } else { [DateTime]$r.updatedAt }
        $span = (Get-Date) - $targetDate.ToLocalTime()
        $timeRaw = if ($span.TotalSeconds -lt 60) { "just now" }
                   elseif ($span.TotalMinutes -lt 60) { "$([int][Math]::Floor($span.TotalMinutes))m ago" }
                   elseif ($span.TotalHours -lt 24) { "$([int][Math]::Floor($span.TotalHours))h ago" }
                   elseif ($span.TotalDays -lt 30) { "$([int][Math]::Floor($span.TotalDays))d ago" }
                   else { $targetDate.ToLocalTime().ToString("dd/MM/yy") }
        $timeCol = "$dim$($timeRaw.PadRight($wUpd))$reset"

        $descRaw = if (-not [string]::IsNullOrWhiteSpace($r.description)) {
            ($r.description -replace "`r?`n", " ").Trim()
        } else { "-" }

        if ($descRaw.Length -gt $wDesc) {
            $descRaw = $descRaw.Substring(0, $wDesc - 1) + "…"
        }
        $descCol = if ($descRaw -eq "-") { "$dim-$reset" } else { $descRaw }

        Write-Host "  $idxCol  $repoCol  $langCol  $starCol  $timeCol  $descCol"
    }
    Write-Host ""
}
