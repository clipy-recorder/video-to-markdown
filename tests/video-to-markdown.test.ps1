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

    # The stub npx is a .cmd file, like the real one can be. cmd.exe would cut the
    # command at an unquoted &, so the options after the link would be lost too.
    $amp = Join-Path $work 'amp'
    $links = [ordered]@{
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLtest123&t=30s'      = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'
        'https://www.youtube.com/watch?app=desktop&v=dQw4w9WgXcQ'               = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'
        'https://youtu.be/dQw4w9WgXcQ?si=abc&t=30'                              = 'https://youtu.be/dQw4w9WgXcQ?si=abc'
        'https://www.loom.com/share/0123456789abcdef0123456789abcdef?sid=a&t=3' = 'https://www.loom.com/share/0123456789abcdef0123456789abcdef?sid=a'
    }
    foreach ($link in $links.Keys) {
        $r = Invoke-Tool $amp @($link, '-Force')
        Check "the & in a link does not cut the command: $link" ($r.Code -eq 0 -and $r.Calls.Count -eq 1 -and $r.Calls[0].Contains("import $($links[$link]) --json --output ")) $r
    }
    $r = Invoke-Tool $amp @('https://www.youtube.com/playlist?si=abc&list=PLtest123&index=2') @{ STUB_MODE = 'playlist' }
    Check 'the & in a playlist link does not cut the command' ($r.Code -eq 0 -and $r.Calls.Count -eq 1 -and $r.Calls[0].Contains('import https://www.youtube.com/playlist?list=PLtest123 --json --output ')) $r
    $r = Invoke-Tool $amp @('https://www.youtube.com/watch?v=dQw4w9WgXcQ', '-L', 'es', '-Force')
    Check '-L is still short for -Language' ($r.Code -eq 0 -and ($r.Calls -join ' ') -match '--language es') $r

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

    # Finished work is never thrown away.
    $l = Join-Path $work 'l'
    $playlistUrl = 'https://www.youtube.com/playlist?list=PLtest123'
    $r = Invoke-Tool $l @($playlistUrl) @{ STUB_MODE = 'playlist' }
    $index = Join-Path $l 'my-course.md'
    $indexText = if (Test-Path $index) { Get-Content -Raw $index } else { '' }
    Check 'a playlist keeps every finished video' ($r.Code -eq 0 -and (Test-Path -LiteralPath (Join-Path $l 'My Course\01 - Intro\recording.md')) -and (Test-Path -LiteralPath (Join-Path $l 'My Course\02 - Setup [draft]\recording.md'))) $r
    Check 'a playlist is written to its final folder, so a rerun can resume' (($r.Calls -join ' ').Contains("--output $l --playlist")) $r
    Check 'a playlist gets an index that links every video' ($r.Out -eq $index -and $indexText.Contains('| 1 | [Intro](My%20Course/01%20-%20Intro/recording.md) | imported |') -and $indexText.Contains('| 2 | [Setup draft](My%20Course/02%20-%20Setup%20%5Bdraft%5D/recording.md) | imported |')) $r
    $r = Invoke-Tool $l @($playlistUrl) @{ STUB_MODE = 'playlist' }
    Check 'a playlist can be run again without -Force' ($r.Code -eq 0 -and $r.Err -match '0 imported, 2 skipped, 0 failed') $r

    $l2 = Join-Path $work 'l2'
    $r = Invoke-Tool $l2 @('https://www.youtube.com/watch?v=aaaaaaaaaa0&list=PLtest123', '-Playlist', '-Limit', '2', '-o', 'docs\course', '-Output', 'videos') @{ STUB_MODE = 'playlist-fail' }
    $index = Join-Path $l2 'docs\course.md'
    $indexText = if (Test-Path $index) { Get-Content -Raw $index } else { '' }
    Check '-Playlist, -Limit, -o and -Output work together' ($r.Code -eq 0 -and ($r.Calls -join ' ') -match '--output \S+\\videos --playlist --limit 2' -and $indexText.Contains('](../videos/My%20Course/01%20-%20Intro/recording.md)')) $r
    Check 'one failed video is reported, the rest are kept' ($r.Err -match '1 imported, 0 skipped, 1 failed' -and $indexText.Contains('| 2 | Setup draft | failed: this video has no captions. |')) $r
    $r = Invoke-Tool $l2 @($playlistUrl, '-Json') @{ STUB_MODE = 'playlist-fail' }
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check '-Json describes a playlist and each video' ($o -and $o.ok -and $o.markdown -like '*my-course.md' -and $o.bundle -like '*My Course' -and $o.playlist.failed -eq 1 -and $o.videos.Count -eq 2 -and $o.videos[0].markdown -like '*recording.md' -and $null -eq $o.videos[1].markdown) $r

    $l3 = Join-Path $work 'l3'; New-Item -ItemType Directory -Path $l3 | Out-Null
    $mine = Join-Path $l3 'my-course.md'; Set-Content -Path $mine -Value 'mine'
    $r = Invoke-Tool $l3 @($playlistUrl) @{ STUB_MODE = 'playlist' }
    Check 'a playlist never replaces a file that is not its index' ($r.Code -eq 1 -and (Get-Content -Raw $mine).Trim() -eq 'mine' -and (Test-Path -LiteralPath (Join-Path $l3 'My Course\01 - Intro\recording.md'))) $r
    $r = Invoke-Tool $l3 @($playlistUrl, '-o', 'my-course.md') @{ STUB_MODE = 'playlist' }
    Check 'with -o that is refused before importing' ($r.Code -eq 1 -and $r.Calls.Count -eq 0) $r

    $l4 = Join-Path $work 'l4'
    $r = Invoke-Tool $l4 @($playlistUrl) @{ STUB_MODE = 'playlist-big' }
    Check 'a very large result is read' ($r.Code -eq 0 -and (Test-Path (Join-Path $l4 'my-course.md'))) $r
    $r = Invoke-Tool $l4 @($playlistUrl)
    Check 'a Clipy CLI without playlist support is reported' ($r.Code -eq 1 -and $r.Err -match '0\.24\.0') $r
    $r = Invoke-Tool $l4 @((Join-Path $d 'demo.vtt'), '-Playlist')
    Check '-Playlist with a file exits 2' ($r.Code -eq 2 -and $r.Calls.Count -eq 0) $r
    $r = Invoke-Tool $l4 @('https://www.youtube.com/watch?v=dQw4w9WgXcQ', '-Limit', '2')
    Check '-Limit without a playlist exits 2' ($r.Code -eq 2 -and $r.Calls.Count -eq 0) $r
    $r = Invoke-Tool $l4 @($playlistUrl, '-Limit', '0')
    Check '-Limit needs a whole number above 0' ($r.Code -eq 2 -and $r.Calls.Count -eq 0) $r

    $k = Join-Path $work 'k'; New-Item -ItemType Directory -Path $k | Out-Null
    $mine = Join-Path $k 'sprint-review.md'; Set-Content -Path $mine -Value 'mine'
    $r = Invoke-Tool $k @('https://www.youtube.com/watch?v=dQw4w9WgXcQ', '-Title', 'Sprint review')
    Check 'a name clash after the import keeps the result' ($r.Code -eq 1 -and (Get-Content -Raw $mine).Trim() -eq 'mine' -and @(Get-ChildItem -Recurse -Force $k -Filter 'recording.arec').Count -eq 1) $r
    $r = Invoke-Tool $k @('https://www.youtube.com/watch?v=dQw4w9WgXcQ', '-Title', 'Sprint review', '-Json')
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check '-Json says where the kept result is' ($o -and $o.ok -eq $false -and $o.recovered -and (Test-Path -LiteralPath $o.recovered)) $r

    $r = Invoke-Tool $f @('-Version')
    Check '-Version' ($r.Code -eq 0 -and $r.Out -match '^video-to-markdown \d') $r
}
finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$script:pass passed, $script:fail failed"
if ($script:fail -ne 0) { exit 1 }
