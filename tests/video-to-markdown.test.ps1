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

$npxEntry = Join-Path $stubs 'node_modules\npm\bin\npx-cli.js'
New-Item -ItemType Directory -Path (Split-Path -Parent $npxEntry) | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'tests\stub-npx.js') -Destination $npxEntry

$script:pass = 0; $script:fail = 0

function Invoke-Tool([string]$dir, [string[]]$arguments, [hashtable]$extraEnv = @{}, [string]$command = '', [string]$shimDir = $stubs) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $calls = Join-Path $work ('calls-' + [guid]::NewGuid() + '.txt'); Set-Content -Path $calls -Value $null
    $errFile = Join-Path $work ('err-' + [guid]::NewGuid() + '.txt')
    $saved = @{ PATH = $env:PATH; CALLS = $env:CALLS }
    foreach ($k in $extraEnv.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k) }
    Push-Location $dir
    # Windows PowerShell 5.1 turns a native command's stderr into a terminating error under 'Stop'.
    $ErrorActionPreference = 'Continue'
    try {
        $env:PATH = "$shimDir;$nodeDir;$env:SystemRoot\System32;$env:SystemRoot"; $env:CALLS = $calls
        foreach ($k in $extraEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $extraEnv[$k]) }
        $out = if ($command) {
            (& $shell -NoProfile -ExecutionPolicy Bypass -Command $command 2>$errFile | Out-String).Trim()
        }
        else {
            (& $shell -NoProfile -ExecutionPolicy Bypass -File $tool @arguments 2>$errFile | Out-String).Trim()
        }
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

    $title = 'Click "Save" now'
    $source = Join-Path $d 'My Demo (take 2).mp4'
    $captions = Join-Path $d 'demo.vtt'
    $argsLog = Join-Path $work 'quoted-title-args.json'
    # Read the title in the child session so its own startup arguments cannot alter it.
    $r = Invoke-Tool (Join-Path $work 'quoted-title') @() @{
        V2M_TEST_TOOL = $tool; V2M_TEST_SOURCE = $source; V2M_TEST_TITLE = $title
        V2M_TEST_CAPTIONS = $captions; V2M_TEST_ARGS_LOG = $argsLog
    } -command '& $env:V2M_TEST_TOOL $env:V2M_TEST_SOURCE -Title $env:V2M_TEST_TITLE -Transcript $env:V2M_TEST_CAPTIONS -Json; exit $LASTEXITCODE'
    $actualArgs = if (Test-Path -LiteralPath $argsLog) { Get-Content -Raw -LiteralPath $argsLog | ConvertFrom-Json }
    $titleIndex = [array]::IndexOf(@($actualArgs), '--title')
    Check 'Clipy receives literal quotes and separate source and caption arguments' ($titleIndex -ge 0 -and $actualArgs[4] -ceq $source -and $actualArgs[($titleIndex + 1)] -ceq $title -and $actualArgs[($titleIndex + 2)] -eq '--transcript' -and $actualArgs[($titleIndex + 3)] -ceq $captions) $r
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check '-Json preserves literal quotes in the title' ($r.Code -eq 0 -and $o.ok -and $o.title -ceq $title) $r
    $heading = "# $title"
    $quotedMarkdown = if ($o.ok) { Get-Content -LiteralPath $o.markdown }
    $quotedArec = if ($o.ok) { Get-Content -LiteralPath (Join-Path $o.bundle 'recording.arec') }
    Check 'the generated Markdown and recording.arec preserve the quoted heading' (($quotedMarkdown -ccontains $heading) -and ($quotedArec -ccontains $heading)) $r

    $forwarder = Join-Path $work 'forwarder'
    New-Item -ItemType Directory -Path $forwarder | Out-Null
    Set-Content -LiteralPath (Join-Path $forwarder 'npx.ps1') -Encoding ASCII -Value @'
[System.IO.File]::WriteAllText($env:V2M_TEST_SHIM_ARGS, (ConvertTo-Json -InputObject $args -Compress))
& node $env:V2M_TEST_NPX_ENTRY @args
exit $LASTEXITCODE
'@
    $forwardedArgsLog = Join-Path $work 'forwarded-args.json'
    $r = Invoke-Tool (Join-Path $work 'forwarded-title') @() @{
        V2M_TEST_TOOL = $tool; V2M_TEST_SOURCE = $source; V2M_TEST_TITLE = $title
        V2M_TEST_CAPTIONS = $captions; V2M_TEST_NPX_ENTRY = $npxEntry; V2M_TEST_SHIM_ARGS = $forwardedArgsLog
    } -shimDir $forwarder -command '& $env:V2M_TEST_TOOL $env:V2M_TEST_SOURCE -Title $env:V2M_TEST_TITLE -Transcript $env:V2M_TEST_CAPTIONS -Json; exit $LASTEXITCODE'
    $forwardedArgs = if (Test-Path -LiteralPath $forwardedArgsLog) { Get-Content -Raw -LiteralPath $forwardedArgsLog | ConvertFrom-Json }
    $titleIndex = [array]::IndexOf(@($forwardedArgs), '--title')
    Check 'a custom PowerShell shim receives the original arguments and converts the input' ($r.Code -eq 0 -and $r.Calls.Count -eq 1 -and $titleIndex -ge 0 -and $forwardedArgs[4] -ceq $source -and $forwardedArgs[($titleIndex + 1)] -ceq $title -and $forwardedArgs[($titleIndex + 3)] -ceq $captions) $r

    $batch = Join-Path $work 'batch-forwarder'
    New-Item -ItemType Directory -Path $batch | Out-Null
    Set-Content -LiteralPath (Join-Path $batch 'npx.cmd') -Encoding ASCII -Value '@node "%V2M_TEST_NPX_ENTRY%" %*'
    $r = Invoke-Tool (Join-Path $work 'batch-title') @($source, '-Title', 'Forwarded title', '-Json') @{
        V2M_TEST_NPX_ENTRY = $npxEntry
    } -shimDir $batch
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check 'a custom batch shim can forward an ordinary conversion' ($r.Code -eq 0 -and $o.ok -and $r.Calls.Count -eq 1 -and ((Get-Content -LiteralPath $o.markdown) -ccontains '# Forwarded title')) $r
    $r = Invoke-Tool (Join-Path $work 'batch-unsafe-title') @() @{
        V2M_TEST_TOOL = $tool; V2M_TEST_SOURCE = $source; V2M_TEST_TITLE = 'Billing & payments'; V2M_TEST_NPX_ENTRY = $npxEntry
    } -shimDir $batch -command '& $env:V2M_TEST_TOOL $env:V2M_TEST_SOURCE -Title $env:V2M_TEST_TITLE -Json; exit $LASTEXITCODE'
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check 'a custom batch shim rejects arguments that cmd could interpret' ($r.Code -eq 1 -and $o -and -not $o.ok -and $o.error -like '*batch shim*' -and $r.Calls.Count -eq 0) $r

    $f = Join-Path $work 'f'
    $r = Invoke-Tool $f @('https://www.youtube.com/watch?v=abcdefghijk') @{ STUB_MODE = 'fail' }
    Check 'a CLI failure exits 1 with its message' ($r.Code -eq 1 -and $r.Err -match 'no usable captions') $r
    Check 'a failure leaves nothing behind' (@(Get-ChildItem -Force $f).Count -eq 0) $r

    $r = Invoke-Tool $f @('https://www.youtube.com/watch?v=abcdefghijk', '-Json') @{ STUB_MODE = 'fail' }
    $o = $null; try { $o = $r.Out | ConvertFrom-Json } catch { $o = $null }
    Check '-Json failure is one object with the code' ($o -and $o.ok -eq $false -and $o.code -eq 'no_captions') $r

    $r = Invoke-Tool $f @((Join-Path $d 'missing.mp4'))
    Check 'a missing file is refused' ($r.Code -eq 1 -and $r.Err -match 'no such file' -and $r.Calls.Count -eq 0) $r

    $r = Invoke-Tool $f @('-Version')
    Check '-Version' ($r.Code -eq 0 -and $r.Out -match '^video-to-markdown \d') $r
}
finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$script:pass passed, $script:fail failed"
if ($script:fail -ne 0) { exit 1 }
