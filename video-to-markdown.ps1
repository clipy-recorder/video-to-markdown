# video-to-markdown for Windows PowerShell 5.1 and PowerShell 7+.
# Turn a YouTube video, a Loom link or a local video file into a Markdown document
# an AI agent (or a person) can read: the timestamped transcript, the key moments
# and a screenshot of each.
#
#   .\video-to-markdown.ps1 "https://www.youtube.com/watch?v=<id>"
#   .\video-to-markdown.ps1 .\demo.mp4 -Transcript demo.vtt -o docs\demo.md
#
# One-shot, without saving the script:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/video-to-markdown.ps1))) <video>
#
# It runs the open-source Clipy CLI (`npx @clipy/cli context import`) and keeps
# the bundle (transcript, frames) in a folder next to your .md file, with the
# Markdown's links rewritten so the screenshots still work.
#
# https://github.com/clipy-recorder/video-to-markdown (Apache-2.0)

param(
    [Parameter(Position = 0)][Alias('s')][string]$Source = '', # -S was short for it before -Screenshots existed
    [Alias('o')][string]$Md = '',
    [string]$Output = '',
    [string]$Title = '',
    [string]$Language = '',
    [string]$Transcript = '',
    [switch]$Screenshots,
    [switch]$Force,
    [switch]$Json,
    [switch]$Help,
    [switch]$Version
)

function Invoke-VideoToMarkdown {
    param([string]$Source, [string]$Md, [string]$Output, [string]$Title, [string]$Language,
        [string]$Transcript, [bool]$Screenshots, [bool]$Force, [bool]$Json, [bool]$Help, [bool]$Version)

    $ErrorActionPreference = 'Stop'
    $toolVersion = '1.0.0'
    $cliVersion = if ($env:CLIPY_CLI_VERSION) { $env:CLIPY_CLI_VERSION } else { 'latest' }
    $cliPackage = "@clipy/cli@$cliVersion"

    if ($Help) {
        Write-Host @'
video-to-markdown: turn any video into Markdown for AI agents and people.

Usage:
  video-to-markdown.ps1 <youtube-url | loom-url | video-file> [options]

Options:
  -o, -Md FILE         Markdown file to write (default: .\<title>.md)
  -Output DIR          Folder for the bundle: transcript, frames, video copy
                       (default: next to the Markdown file, named like it)
  -Title TEXT          Title for the document (default: the video's title)
  -Language CODE       Caption or transcription language, e.g. es (default: en)
  -Transcript FILE     Use your own captions: a .vtt, .srt or transcript.json
  -Screenshots         YouTube: add a screenshot where the speaker points at
                       something on screen (needs ffmpeg, downloads the video)
  -Force               Replace an existing Markdown file and bundle
  -Json                Print one JSON object with the paths instead of text
  -Help                Show this help
  -Version             Show the version

Video files are transcribed on your machine. That needs a one-time download of
the on-device speech model (about 140 MB), or pass -Transcript:
  npx @clipy/cli models download english-fast; npx @clipy/cli speech install

Environment:
  CLIPY_CLI_VERSION    Version of @clipy/cli to run (default: latest)
'@
        return 0
    }
    if ($Version) { Write-Output "video-to-markdown $toolVersion"; return 0 }

    # Escaped, so that names in any language survive the console's code page.
    function ConvertTo-AsciiJson($o) {
        return [regex]::Replace(($o | ConvertTo-Json -Compress), '[^\x00-\x7F]', [System.Text.RegularExpressions.MatchEvaluator] { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    }

    function Fail([string]$message, [string]$code = '', [string]$remediation = '', [int]$exitCode = 1) {
        if ($Json) {
            $o = [ordered]@{ ok = $false; error = $message }
            if ($code) { $o.code = $code }
            if ($remediation) { $o.remediation = $remediation }
            Write-Output (ConvertTo-AsciiJson $o)
        }
        else {
            [Console]::Error.WriteLine("video-to-markdown: $message")
            if ($remediation) { [Console]::Error.WriteLine("  next: $remediation") }
        }
        return $exitCode
    }

    if (-not $Source) { return (Fail 'give a YouTube link, a Loom link or a video file (see -Help)' -exitCode 2) }
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) { return (Fail 'Node.js 18.17 or later is needed: https://nodejs.org') }
    if (-not (Get-Command npx -ErrorAction SilentlyContinue)) { return (Fail 'npx was not found. It ships with Node.js: https://nodejs.org') }

    $isUrl = $Source -match '^https?://'
    if (-not $isUrl -and -not (Test-Path -LiteralPath $Source -PathType Leaf)) { return (Fail "no such file: $Source") }
    # A video file always gets screenshots, so only a link needs the option.
    if (-not $isUrl) { $Screenshots = $false }
    if ($Screenshots -and $Source -notmatch 'youtube\.com/|youtu\.be/') { return (Fail '-Screenshots works with YouTube links only' -exitCode 2) }
    if ($Transcript -and -not (Test-Path -LiteralPath $Transcript -PathType Leaf)) { return (Fail "no such caption file: $Transcript") }

    $cwd = (Get-Location).ProviderPath
    function Resolve-Full([string]$p) { [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($cwd, $p)) }

    if ($Md) {
        if ($Md -notmatch '\.(md|markdown)$') { $Md = "$Md.md" }
        $Md = Resolve-Full $Md
        $parent = Split-Path -Parent $Md
        if ((Test-Path -LiteralPath $Md) -and -not $Force) {
            return (Fail "$Md already exists. Add -Force to replace it, or choose another name with -o.")
        }
    }
    else { $parent = $cwd }
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    if ($Output) { $Output = Resolve-Full $Output }

    $staging = Join-Path $parent ('.video-to-markdown.' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $staging | Out-Null
    $savedLanguage = $env:CLIPY_TRANSCRIBE_LANGUAGE
    $savedEncoding = [Console]::OutputEncoding
    $utf8 = New-Object System.Text.UTF8Encoding $false
    try {
        $cliArgs = @('-y', $cliPackage, 'context', 'import', $Source, '--json')
        if (-not $isUrl) {
            # The folder name becomes the recording id inside the Markdown.
            $id = if ($Md) { [System.IO.Path]::GetFileNameWithoutExtension($Md) } else { [System.IO.Path]::GetFileNameWithoutExtension($Source) }
            $id = $id -replace '[^A-Za-z0-9._-]', '-'
            if (-not $id) { $id = 'video' }
            $cliArgs += @('--local', '--out', (Join-Path $staging $id))
            # Local transcription reads its language from this variable.
            if ($Language) { $env:CLIPY_TRANSCRIBE_LANGUAGE = $Language }
        }
        else {
            $cliArgs += @('--output', $staging)
            if ($Language) { $cliArgs += @('--language', $Language) }
        }
        if ($Title) { $cliArgs += @('--title', $Title) }
        if ($Transcript) { $cliArgs += @('--transcript', (Resolve-Full $Transcript)) }

        if (-not $Json) { [Console]::Error.WriteLine("Turning $Source into Markdown with the Clipy CLI...") }
        # The CLI prints UTF-8. Without this, Windows PowerShell 5.1 garbles the title.
        try { [Console]::OutputEncoding = $utf8 } catch { Write-Verbose "No console to set: $_" }
        $raw = (@() | & npx @cliArgs) -join "`n"
        $status = $LASTEXITCODE

        if (-not $raw.Trim()) { return (Fail "the Clipy CLI printed nothing (exit $status). Run it by hand to see why: npx @clipy/cli context import <video>") }
        try { $r = $raw | ConvertFrom-Json } catch { return (Fail "the Clipy CLI did not return JSON (exit $status). Output: $raw") }
        if ($r.ok -ne $true) {
            $msg = if ($r.error) { [string]$r.error } else { "the import failed (exit $status)" }
            return (Fail $msg ([string]$r.code) ([string]$r.remediation))
        }

        # The first import finds the moments where the speaker points at something ("look
        # here"). The second one cuts a frame at each. If it fails, the first result stays.
        $screenshotWarning = ''
        if ($Screenshots) {
            $times = ''
            $manifestFile = Join-Path ([string]$r.bundlePath) 'manifest.json'
            if (Test-Path -LiteralPath $manifestFile) {
                $manifest = [System.IO.File]::ReadAllText($manifestFile, $utf8) | ConvertFrom-Json
                $times = @($manifest.sufficiency.gaps | Where-Object { $_ } | ForEach-Object { [math]::Floor($_.timestampMs / 1000) }) -join ','
            }
            if (-not $times) { $screenshotWarning = 'no moment that needs a screenshot was found' }
            else {
                $raw = (@() | & npx @cliArgs --frame-at $times) -join "`n"
                if ($LASTEXITCODE -eq 0) { $r = $raw | ConvertFrom-Json }
                else { $screenshotWarning = 'the screenshots could not be added, so this is the transcript only' }
            }
        }

        $builtDir = if ($r.dir) { [string]$r.dir } else { [string]$r.bundlePath }
        $arecPath = if ($r.arec) { [string]$r.arec } elseif ($r.contextPath) { [string]$r.contextPath } elseif ($builtDir) { Join-Path $builtDir 'recording.arec' } else { '' }
        if (-not $builtDir -or -not $arecPath -or -not (Test-Path -LiteralPath $arecPath)) {
            return (Fail 'the Clipy CLI reported success but no recording.arec was found')
        }
        $arec = [System.IO.File]::ReadAllText($arecPath, $utf8)

        # A URL import knows the title of the video. A local file import does not
        # (its heading is generic), so a file is named after the file unless -Title is given.
        $heading = ''
        $hm = [regex]::Match($arec, '(?m)^# (.+)$')
        if ($hm.Success) { $heading = $hm.Groups[1].Value.Trim() }
        $docTitle = if ($Title) { $Title } elseif ($isUrl) { if ($r.title) { [string]$r.title } else { $heading } } else { '' }

        # Letters and digits of any language stay; only a to z lose their accents.
        function ConvertTo-Slug([string]$s) {
            $t = $s.Normalize([System.Text.NormalizationForm]::FormKD).ToLowerInvariant() -replace '(?<=[a-z])[\u0300-\u036f]+', '' -replace '[\u200c\u200d]', ''
            $t = $t.Normalize() -replace '\.(mp4|mov|m4v|webm|mkv|avi)$', ''
            $t = ($t -replace '[^\p{L}\p{M}\p{N}]+', '-').Trim('-')
            if ($t.Length -gt 60) { $t = $t.Substring(0, 60).TrimEnd('-') }
            return $t
        }
        function Get-SourceName {
            $yt = [regex]::Match($Source, '(?:v=|youtu\.be/|shorts/)([\w-]{6,})')
            if ($yt.Success) { return 'youtube-' + $yt.Groups[1].Value }
            $loom = [regex]::Match($Source, '(?i)loom\.com/(?:share|embed)/([0-9a-f]{8})')
            if ($loom.Success) { return 'loom-' + $loom.Groups[1].Value }
            return [System.IO.Path]::GetFileNameWithoutExtension($Source)
        }
        $slug = ConvertTo-Slug $docTitle
        if (-not $slug) { $slug = ConvertTo-Slug (Get-SourceName) }
        if (-not $slug) { $slug = 'video' }

        $mdPath = if ($Md) { $Md } else { Join-Path $parent "$slug.md" }
        $bundle = if ($Output) { $Output } else { Join-Path (Split-Path -Parent $mdPath) ([System.IO.Path]::GetFileNameWithoutExtension($mdPath)) }

        if ((Test-Path -LiteralPath $mdPath) -and -not $Force) {
            return (Fail "$mdPath already exists. Add -Force to replace it, or choose another name with -o.")
        }
        if (Test-Path -LiteralPath $bundle) {
            if (-not $Force) { return (Fail "$bundle already exists. Add -Force to replace it, or choose another folder with -Output.") }
            if (-not (Test-Path -LiteralPath (Join-Path $bundle 'recording.arec'))) {
                return (Fail "$bundle exists and is not a video-to-markdown bundle, so it was left alone. Choose another folder with -Output.")
            }
            Remove-Item -LiteralPath $bundle -Recurse -Force
        }
        New-Item -ItemType Directory -Path (Split-Path -Parent $bundle) -Force | Out-Null
        try { Move-Item -LiteralPath $builtDir -Destination $bundle }
        catch { Copy-Item -LiteralPath $builtDir -Destination $bundle -Recurse; Remove-Item -LiteralPath $builtDir -Recurse -Force }

        # status.json records where the CLI wrote recording.arec: point it at the new place.
        $statusFile = Join-Path $bundle 'status.json'
        if (Test-Path -LiteralPath $statusFile) {
            try {
                $st = [System.IO.File]::ReadAllText($statusFile, $utf8) | ConvertFrom-Json
                if ($st.PSObject.Properties.Name -contains 'arecPath') {
                    $st.arecPath = Join-Path $bundle 'recording.arec'
                    [System.IO.File]::WriteAllText($statusFile, ($st | ConvertTo-Json -Depth 10) + "`n", $utf8)
                }
            }
            catch { Write-Verbose "Could not update status.json: $_" }
        }

        # Point relative links at the bundle folder, as seen from the Markdown file.
        $fromUri = New-Object System.Uri ((Split-Path -Parent $mdPath).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar)
        $toUri = New-Object System.Uri ($bundle.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar)
        $rel = [System.Uri]::UnescapeDataString($fromUri.MakeRelativeUri($toUri).ToString()).TrimEnd('/')
        if (-not $rel) { $rel = '.' }
        $relink = {
            param([string]$p)
            if ($p -match '^([a-zA-Z][a-zA-Z0-9+.-]*:|/|#)') { return $p }
            return "$rel/$p"
        }
        # Under each frame of a YouTube video, link to that moment of the video.
        $manifestFile = Join-Path $bundle 'manifest.json'
        $video = if (Test-Path -LiteralPath $manifestFile) { ([System.IO.File]::ReadAllText($manifestFile, $utf8) | ConvertFrom-Json).source.canonicalUrl } else { '' }
        $watchLink = {
            param($m)
            if (-not $video) { return $m.Value }
            $seconds = 0
            foreach ($n in $m.Groups[1].Value.Split(':')) { $seconds = $seconds * 60 + [int]$n }
            return "$($m.Value)`n[Watch from $($m.Groups[1].Value)]($video&t=${seconds}s)"
        }
        $out = [regex]::Replace($arec, '(?m)^!\[frame at ([\d:]+)\].*$', [System.Text.RegularExpressions.MatchEvaluator] $watchLink)
        $out = $out.Replace('`frames/', "``$rel/frames/")
        $out = [regex]::Replace($out, '\]\(([^)\s]+)\)', [System.Text.RegularExpressions.MatchEvaluator] { param($m) '](' + (& $relink $m.Groups[1].Value) + ')' })
        $out = [regex]::Replace($out, '("frame_url":\s*")([^"]+)(")', [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Groups[1].Value + (& $relink $m.Groups[2].Value) + $m.Groups[3].Value })
        [System.IO.File]::WriteAllText($mdPath, $out, $utf8)

        $framesDir = Join-Path $bundle 'frames'
        $frames = if (Test-Path -LiteralPath $framesDir) { @(Get-ChildItem -LiteralPath $framesDir -File | Where-Object { $_.Extension -match '^\.(jpe?g|png|webp)$' }).Count } else { 0 }
        $warnings = @()
        if ($r.warnings) { foreach ($w in $r.warnings) { $warnings += $(if ($w -is [string]) { $w } elseif ($w.code -eq 'ffmpeg_missing') { "$($w.error) Install it with: $($w.remediation)" } elseif ($w.error) { [string]$w.error } else { ($w | ConvertTo-Json -Compress) }) } }

        if ($screenshotWarning) { $warnings += $screenshotWarning }

        if ($Json) {
            $titleOut = if ($docTitle) { $docTitle } else { $null }
            Write-Output (ConvertTo-AsciiJson ([ordered]@{ ok = $true; markdown = $mdPath; bundle = $bundle; title = $titleOut; frames = $frames; warnings = $warnings }))
        }
        else {
            foreach ($w in $warnings) { [Console]::Error.WriteLine("warning: $w") }
            $plural = if ($frames -eq 1) { '' } else { 's' }
            [Console]::Error.WriteLine("Wrote $mdPath (bundle: $bundle, $frames screenshot$plural)")
            Write-Output $mdPath
        }
        return 0
    }
    finally {
        $env:CLIPY_TRANSCRIBE_LANGUAGE = $savedLanguage
        if ([Console]::OutputEncoding.CodePage -ne $savedEncoding.CodePage) { [Console]::OutputEncoding = $savedEncoding }
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# The function's output is the result lines, then the exit code last.
$results = @(Invoke-VideoToMarkdown -Source $Source -Md $Md -Output $Output -Title $Title -Language $Language -Transcript $Transcript `
        -Screenshots $Screenshots.IsPresent -Force $Force.IsPresent -Json $Json.IsPresent -Help $Help.IsPresent -Version $Version.IsPresent)
$exitCode = [int]$results[-1]
if ($results.Count -gt 1) { $results[0..($results.Count - 2)] | ForEach-Object { Write-Output $_ } }

# Exit only when run as a script file; code run through [scriptblock]::Create
# or dot-sourcing shares your session, and exit would close it.
$ranFromFile = [bool]${function:Invoke-VideoToMarkdown}.File
if ($ranFromFile -and $MyInvocation.InvocationName -ne '.') { exit $exitCode }
