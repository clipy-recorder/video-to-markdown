# Tests for video-to-markdown.ps1 on Windows. A stub npx (tests/stub-npx.js)
# imitates the Clipy CLI, so nothing is downloaded and no video is processed.
#
#   pwsh -NoProfile -File tests/video-to-markdown.test.ps1
#   powershell -NoProfile -File tests/video-to-markdown.test.ps1
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$tool = Join-Path $root 'video-to-markdown.ps1'
$shell = (Get-Process -Id $PID).Path
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('v2m-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
$nodeDir = Split-Path -Parent (Get-Command node -CommandType Application | Select-Object -First 1).Source
$stubs = Join-Path $work 'stubs'
New-Item -ItemType Directory -Path $stubs | Out-Null
Set-Content -Path (Join-Path $stubs 'npx.cmd') -Encoding ASCII -Value "@node ""$root\tests\stub-npx.js"" %*"

$script:pass = 0; $script:fail = 0

function Invoke-Tool([string]$dir, [string[]]$arguments, [hashtable]$extraEnv = @{}) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $calls = Join-Path $work ('calls-' + [guid]::NewGuid() + '.txt'); Set-Content -Path $calls -Value $null
    $errFile = Join-Path $work ('err-' + [guid]::NewGuid() + '.txt')
    $saved = @{ PATH = $env:PATH; CALLS = $env:CALLS }
    foreach ($k in $extraEnv.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k) }
    Push-Location $dir
    # Windows PowerShell 5.1 turns a native command's stderr into a terminating error under 'Stop'.
    $ErrorActionPreference = 'Continue'
    try {
        $env:PATH = "$stubs;$nodeDir;$env:SystemRoot\System32;$env:SystemRoot"; $env:CALLS = $calls
        foreach ($k in $extraEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $extraEnv[$k]) }
        $out = (& $shell -NoProfile -ExecutionPolicy Bypass -File $tool @arguments 2>$errFile | Out-String).Trim()
        $code = $LASTEXITCODE
    }
    finally {
        Pop-Location
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
    $err = if (Test-Path $errFile) { Get-Content -Raw $errFile } else { '' }
    $logged = @(Get-Content $calls | Where-Object { $_ } | ForEach-Object { $_.Trim() })
    # Windows PowerShell 5.1 wraps a child's error text at the console width.
    return @{ Out = $out; Err = ([string]$err -replace '\s+', ' '); Code = $code; Calls = $logged }
}

function Check([string]$name, [bool]$ok, $r) {
    if ($ok) { $script:pass++; Write-Host "ok   $name" }
    else {
        $script:fail++; Write-Host "FAIL $name" -ForegroundColor Red
        if ($r) { Write-Host "     exit: $($r.Code)`n     calls: $($r.Calls -join ' | ')`n     stdout: $($r.Out)`n     stderr: $($r.Err)" }
    }
}

try {
    $d = Join-Path $work 'a'; New-Item -ItemType Directory -Path $d | Out-Null
    Set-Content -Path (Join-Path $d 'My Demo (take 2).mp4') -Value 'video'
    Set-Content -Path (Join-Path $d 'demo.vtt') -Value 'WEBVTT'

    $r = Invoke-Tool $d @('My Demo (take 2).mp4', '-Transcript', 'demo.vtt')
    $md = Join-Path $d 'my-demo-take-2.md'
    Check 'file import exits 0' ($r.Code -eq 0) $r
    Check 'file import uses --local and --out' (@($r.Calls | Where-Object { $_ -like '*context import*--local --out *' }).Count -eq 1) $r
    Check 'file is named after the file' (Test-Path $md) $r
    Check 'stdout is the Markdown path' ($r.Out -eq $md) $r
    Check 'bundle sits next to it' (Test-Path (Join-Path $d 'my-demo-take-2\frames\000000006000.jpg')) $r
    $text = if (Test-Path $md) { Get-Content -Raw $md } else { '' }
    Check 'image links point into the bundle' ($text.Contains('](my-demo-take-2/frames/000000006000.jpg)')) $r
    Check 'frame_url points into the bundle' ($text.Contains('"frame_url": "my-demo-take-2/frames/000000006000.jpg"')) $r
    Check 'web links and anchors are left alone' ($text.Contains('](https://arecformat.org/spec)') -and $text.Contains('](#transcript)')) $r
    Check 'no staging folder is left behind' (-not (Get-ChildItem -Force $d | Where-Object { $_.Name -like '.video-to-markdown.*' })) $r

    $r = Invoke-Tool $d @('My Demo (take 2).mp4')
    Check 'an existing result is refused' ($r.Code -eq 1 -and $r.Err -match 'already exists') $r

    $r = Invoke-Tool $d @('My Demo (take 2).mp4', '-o', 'notes\demo', '-Force')
    Check '-o works and gets .md' ($r.Code -eq 0 -and (Test-Path (Join-Path $d 'notes\demo.md'))) $r

    $u = Join-Path $work 'u'
    $r = Invoke-Tool $u @('https://www.youtube.com/watch?v=dQw4w9WgXcQ', '-Language', 'es')
    Check 'URL import uses --output and --language' (($r.Calls -join ' ') -match '--output .* --language es' -and ($r.Calls -join ' ') -notmatch '--local') $r
    Check 'URL import is named after the video title' (Test-Path (Join-Path $u 'how-to-deploy-a-cafe-demo.md')) $r

    $r = Invoke-Tool $u @('https://www.loom.com/share/0123456789abcdef0123456789abcdef', '-Title', 'Sprint review', '-Json')
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check '-Json prints one object with the paths' ($o -and $o.ok -and $o.markdown -like '*sprint-review.md' -and $o.bundle -like '*sprint-review') $r

    $n = Join-Path $work 'n'
    $r = Invoke-Tool $n @((Join-Path $d 'My Demo (take 2).mp4'), '-o', 'notes\demo.md', '-Output', 'assets\videos\demo')
    $ntext = if (Test-Path (Join-Path $n 'notes\demo.md')) { Get-Content -Raw (Join-Path $n 'notes\demo.md') } else { '' }
    Check '-Output puts the bundle elsewhere, links follow' ($ntext.Contains('](../assets/videos/demo/frames/000000006000.jpg)')) $r

    $f = Join-Path $work 'f'
    $r = Invoke-Tool $f @('https://www.youtube.com/watch?v=abcdefghijk') @{ STUB_MODE = 'fail' }
    Check 'a CLI failure exits 1 with its message' ($r.Code -eq 1 -and $r.Err -match 'no usable captions') $r
    Check 'a failure leaves nothing behind' (@(Get-ChildItem -Force $f).Count -eq 0) $r

    $r = Invoke-Tool $f @('https://www.youtube.com/watch?v=abcdefghijk', '-Json') @{ STUB_MODE = 'fail' }
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check '-Json failure is one object with the code' ($o -and $o.ok -eq $false -and $o.code -eq 'no_captions') $r

    $r = Invoke-Tool $f @((Join-Path $d 'missing.mp4'))
    Check 'a missing file is refused' ($r.Code -eq 1 -and $r.Err -match 'no such file' -and $r.Calls.Count -eq 0) $r

    # -Screenshots imports a YouTube video twice: once to find the moments, once to cut them.
    $s = Join-Path $work 's'; $yt = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'
    $r = Invoke-Tool $s @($yt, '-Screenshots', '-o', 'demo.md')
    $text = if (Test-Path (Join-Path $s 'demo.md')) { Get-Content -Raw (Join-Path $s 'demo.md') } else { '' }
    Check '-Screenshots cuts a frame at each moment that needs one' ($r.Code -eq 0 -and $r.Calls.Count -eq 2 -and $r.Calls[1].EndsWith('--frame-at 6,65')) $r
    Check 'a screenshot is shown, with a link to that moment' ($text.Contains("![frame at 01:05](demo/frames/000000.jpg)`n[Watch from 01:05](https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=65s)`n")) $r
    Check 'the list of frames points into the bundle' ($text.Contains('`demo/frames/000000.jpg`')) $r
    $r = Invoke-Tool $s @($yt, '-o', 'plain.md')
    Check 'without -Screenshots nothing changes' ($r.Calls.Count -eq 1 -and -not (Get-Content -Raw (Join-Path $s 'plain.md')).Contains('Watch from')) $r
    $r = Invoke-Tool $s @($yt, '-Screenshots', '-o', 'none.md') @{ STUB_MODE = 'no-gaps' }
    Check 'no such moment: transcript only, and it says so' ($r.Code -eq 0 -and $r.Calls.Count -eq 1 -and $r.Err -match 'warning: no moment') $r
    $r = Invoke-Tool $s @($yt, '-Screenshots', '-o', 'kept.md', '-Json') @{ STUB_MODE = 'frames-fail' }
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check 'if the screenshots fail, the transcript is kept' ($o -and $o.ok -and $o.frames -eq 0 -and "$($o.warnings)" -match 'could not be added' -and (Test-Path (Join-Path $s 'kept.md'))) $r
    $r = Invoke-Tool $s @($yt, '-Screenshots', '-o', 'ff.md') @{ STUB_MODE = 'no-ffmpeg' }
    Check 'a missing ffmpeg says how to install it' ($r.Code -eq 0 -and $r.Err -match 'Install it with: brew install ffmpeg') $r
    $r = Invoke-Tool $s @('https://www.loom.com/share/0123456789abcdef0123456789abcdef', '-Screenshots')
    Check '-Screenshots with a Loom link exits 2' ($r.Code -eq 2 -and $r.Calls.Count -eq 0) $r
    $r = Invoke-Tool $s @((Join-Path $d 'My Demo (take 2).mp4'), '-Screenshots', '-o', 'file.md')
    Check 'a video file has screenshots anyway: one import' ($r.Code -eq 0 -and $r.Calls.Count -eq 1) $r

    # Written as code points: Windows PowerShell 5.1 does not read this file as UTF-8.
    $h = Join-Path $work 'h'; New-Item -ItemType Directory -Path $h | Out-Null
    $meeting = -join [char[]](0x92E, 0x940, 0x91F, 0x93F, 0x902, 0x917)
    $python = (-join [char[]](0x92A, 0x93E, 0x907, 0x925, 0x928)) + '-' + (-join [char[]](0x92D, 0x93E, 0x917)) + '-1'
    Set-Content -LiteralPath (Join-Path $h "$meeting.mp4") -Value 'video'
    $r = Invoke-Tool $h @("$meeting.mp4")
    Check 'a Hindi file name is kept' ($r.Code -eq 0 -and (Test-Path -LiteralPath (Join-Path $h "$meeting.md"))) $r
    $r = Invoke-Tool $h @($yt, '-Json') @{ STUB_MODE = 'hindi' }
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check 'a Hindi video title is kept, also in -Json' ($o -and $o.markdown -eq (Join-Path $h "$python.md") -and (Test-Path -LiteralPath $o.markdown)) $r

    $r = Invoke-Tool $f @('-Version')
    Check '-Version' ($r.Code -eq 0 -and $r.Out -match '^video-to-markdown \d') $r
}
finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$script:pass passed, $script:fail failed"
if ($script:fail -ne 0) { exit 1 }
