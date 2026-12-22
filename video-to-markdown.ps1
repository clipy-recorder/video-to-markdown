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
    [Parameter(Position = 0)][string]$Source = '',
    [Alias('o')][string]$Md = '',
    [string]$Output = '',
    [string]$Title = '',
    [Alias('l')][string]$Language = '', # -L was short for it before -Limit existed
    [string]$Transcript = '',
    [switch]$Playlist,
    [string]$Limit = '',
    [switch]$Force,
    [switch]$Json,
    [switch]$Help,
    [switch]$Version
)

function Invoke-VideoToMarkdown {
    param([string]$Source, [string]$Md, [string]$Output, [string]$Title, [string]$Language,
        [string]$Transcript, [bool]$Playlist, [string]$Limit, [bool]$Force, [bool]$Json, [bool]$Help, [bool]$Version)

    $ErrorActionPreference = 'Stop'
    $toolVersion = '1.0.0'
    $cliVersion = if ($env:CLIPY_CLI_VERSION) { $env:CLIPY_CLI_VERSION } else { 'latest' }
    $cliPackage = "@clipy/cli@$cliVersion"

    if ($Help) {
        Write-Host @'
video-to-markdown: turn any video into Markdown for AI agents and people.

Usage:
  video-to-markdown.ps1 <youtube-url | playlist-url | loom-url | video-file> [options]

Options:
  -o, -Md FILE         Markdown file to write (default: .\<title>.md)
  -Output DIR          Folder for the bundle: transcript, frames, video copy
                       (default: next to the Markdown file, named like it)
                       For a playlist: where the playlist's folder is created
  -Title TEXT          Title for the document (default: the video's title)
  -Language CODE       Caption or transcription language, e.g. es (default: en)
  -Transcript FILE     Use your own captions: a .vtt, .srt or transcript.json
  -Playlist            Import the whole playlist of a link that has &list=
                       (a youtube.com/playlist link does this by itself)
  -Limit N             Import only the first N videos of a playlist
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

    $status = 1 # the exit code of the Clipy CLI; not 0 until it has finished
    $staging = ''
    $recovered = ''
    # Finished work still in the staging folder means a later step failed.
    function Test-FinishedWork {
        if (-not $staging -or $status -ne 0) { return $false }
        return @(Get-ChildItem -LiteralPath $staging -Recurse -Force -Filter 'recording.arec' -ErrorAction SilentlyContinue).Count -gt 0
    }

    function Fail([string]$message, [string]$code = '', [string]$remediation = '', [int]$exitCode = 1) {
        if ($Json) {
            $o = [ordered]@{ ok = $false; error = $message }
            if ($code) { $o.code = $code }
            if ($remediation) { $o.remediation = $remediation }
            if (Test-FinishedWork) { $o.recovered = $recovered }
            Write-Output ($o | ConvertTo-Json -Compress)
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
    $isPlaylist = $Playlist -or $Source -match '^https?://([^/]+\.)?youtube\.com/playlist.*list='
    if ($isPlaylist -and -not $isUrl) { return (Fail '-Playlist needs a YouTube playlist link, not a file' -exitCode 2) }
    if ($Limit) {
        if (-not $isPlaylist) { return (Fail '-Limit only applies to a YouTube playlist' -exitCode 2) }
        if ($Limit -notmatch '^[1-9][0-9]*$') { return (Fail "-Limit needs a whole number above 0 (got '$Limit')" -exitCode 2) }
    }
    # npx can be a .cmd file, and cmd.exe would read the & of a link as the start of
    # another command. Keep only the part that names the playlist or the video.
    if ($isPlaylist -and $Source -match '^https?://([^/]+\.)?youtu(be\.com|\.be)/.*[?&]list=([\w-]+)') {
        $Source = "https://www.youtube.com/playlist?list=$($Matches[3])"
    }
    elseif ($isUrl -and $Source.Contains('&')) {
        $Source = if ($Source -match '^([^?]+)\?(?:.*&)?(v=[\w-]+)') { "$($Matches[1])?$($Matches[2])" } else { $Source.Split('&')[0] }
    }
    if ($Transcript -and -not (Test-Path -LiteralPath $Transcript -PathType Leaf)) { return (Fail "no such caption file: $Transcript") }

    $cwd = (Get-Location).ProviderPath
    function Resolve-Full([string]$p) { [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($cwd, $p)) }

    function Get-RelativePath([string]$fromDir, [string]$to) {
        $fromUri = New-Object System.Uri ($fromDir.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar)
        return [System.Uri]::UnescapeDataString($fromUri.MakeRelativeUri((New-Object System.Uri $to)).ToString()).TrimEnd('/')
    }

    # The index of a playlist starts with this line, so a later run knows the file
    # is its own and may update it. The playlist's id follows.
    $indexMarker = '<!-- video-to-markdown playlist:'
    function Get-FirstLine([string]$p) { return [string](Get-Content -LiteralPath $p -TotalCount 1) }

    if ($Md) {
        if ($Md -notmatch '\.(md|markdown)$') { $Md = "$Md.md" }
        $Md = Resolve-Full $Md
        $parent = Split-Path -Parent $Md
        $isIndex = $isPlaylist -and (Test-Path -LiteralPath $Md -PathType Leaf) -and (Get-FirstLine $Md).StartsWith($indexMarker, [System.StringComparison]::Ordinal)
        if ((Test-Path -LiteralPath $Md) -and -not $Force -and -not $isIndex) {
            return (Fail "$Md already exists. Add -Force to replace it, or choose another name with -o.")
        }
    }
    else { $parent = $cwd }
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    if ($Output) { $Output = Resolve-Full $Output }

    $suffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $recovered = Join-Path $parent "recovered-$suffix"
    $staging = Join-Path $parent ".video-to-markdown.$suffix"
    New-Item -ItemType Directory -Path $staging | Out-Null
    $savedLanguage = $env:CLIPY_TRANSCRIBE_LANGUAGE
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
            if ($isPlaylist) {
                # A playlist is written straight to its final folder, not to the staging
                # folder: the CLI finds the finished videos there and a rerun skips them.
                $playlistParent = if ($Output) { $Output } else { $parent }
                $cliArgs += @('--output', $playlistParent, '--playlist')
                if ($Limit) { $cliArgs += @('--limit', $Limit) }
                if ($Force) { $cliArgs += '--force' }
            }
            else { $cliArgs += @('--output', $staging) }
            if ($Language) { $cliArgs += @('--language', $Language) }
        }
        if ($Title) { $cliArgs += @('--title', $Title) }
        if ($Transcript) { $cliArgs += @('--transcript', (Resolve-Full $Transcript)) }

        if (-not $Json) { [Console]::Error.WriteLine("Turning $Source into Markdown with the Clipy CLI...") }
        $raw = (@() | & npx @cliArgs) -join "`n"
        $status = $LASTEXITCODE

        if (-not $raw.Trim()) { return (Fail "the Clipy CLI printed nothing (exit $status). Run it by hand to see why: npx @clipy/cli context import <video>") }
        try { $r = $raw | ConvertFrom-Json } catch { return (Fail "the Clipy CLI did not return JSON (exit $status). Output: $raw") }
        if ($r.ok -ne $true) {
            $msg = if ($r.error) { [string]$r.error } else { "the import failed (exit $status)" }
            return (Fail $msg ([string]$r.code) ([string]$r.remediation))
        }

        $utf8 = New-Object System.Text.UTF8Encoding $false
        function ConvertTo-Slug([string]$s) {
            if (-not $s) { return '' }
            $d = $s.Normalize([System.Text.NormalizationForm]::FormD)
            $sb = New-Object System.Text.StringBuilder
            foreach ($ch in $d.ToCharArray()) {
                if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
            }
            $t = $sb.ToString().ToLowerInvariant() -replace '\.(mp4|mov|m4v|webm|mkv|avi)$', ''
            $t = ($t -replace '[^a-z0-9]+', '-').Trim('-')
            if ($t.Length -gt 60) { $t = $t.Substring(0, 60).TrimEnd('-') }
            return $t
        }

        if ($isPlaylist) {
            if (-not $r.playlistDir) {
                $where = if ($r.bundlePath) { ". The video is in $($r.bundlePath)" } else { '' }
                return (Fail "this version of the Clipy CLI imported one video, not the playlist. Playlists need @clipy/cli 0.24.0 or later$where")
            }
            $playlistDir = [string]$r.playlistDir
            $name = [string]$r.playlist.title
            $indexName = ConvertTo-Slug $name
            if (-not $indexName) { $indexName = Split-Path -Leaf $playlistDir }
            $mdPath = if ($Md) { $Md } else { Join-Path $parent "$indexName.md" }
            $firstLine = "$indexMarker $($r.playlist.id) -->"
            if ((Test-Path -LiteralPath $mdPath) -and -not $Force -and (Get-FirstLine $mdPath) -cne $firstLine) {
                return (Fail "$mdPath already exists and is not the index of this playlist, so it was left alone. The videos are in $playlistDir. Choose another name for the index with -o.")
            }
            # Titles come from YouTube: drop what Markdown or HTML would interpret.
            function ConvertTo-PlainText([string]$s) { return ($s -replace '[\[\]<>`|\\\s]+', ' ').Trim() }
            $mdDir = Split-Path -Parent $mdPath
            $videos = @(foreach ($e in $r.entries) {
                    $file = $null
                    if ($e.bundle) {
                        $dir = Join-Path $playlistDir ([System.IO.Path]::GetFileName([string]$e.bundle))
                        $file = @('recording.md', 'recording.arec') | ForEach-Object { Join-Path $dir $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
                    }
                    $problem = if ($e.error) { [string]$e.error.error } else { $null }
                    [ordered]@{ position = $e.position; title = $e.title; url = $e.url; status = $e.status; markdown = $file; error = $problem }
                })
            # A table, not a numbered list: Markdown would renumber a list with a gap in it.
            $rows = @(foreach ($v in $videos) {
                    $cell = ConvertTo-PlainText $v.title
                    if ($v.markdown) {
                        $parts = (Get-RelativePath $mdDir $v.markdown).Split('/') | ForEach-Object { [System.Uri]::EscapeDataString($_).Replace('(', '%28').Replace(')', '%29') }
                        $cell = "[$cell]($($parts -join '/'))"
                    }
                    $state = ([string]$v.status).Replace('_', ' ')
                    if ($v.error) { $state += ': ' + (ConvertTo-PlainText $v.error) }
                    "| $($v.position) | $cell | $state |"
                })
            $summary = "$($r.imported) imported, $($r.skipped) skipped, $($r.failed) failed, $($r.notAttempted) not attempted"
            $heading = ConvertTo-PlainText $name
            if (-not $heading) { $heading = 'Playlist' }
            $lines = @($firstLine, '', "# $heading", '', "Last run: $summary.", '', '| # | Video | Status |', '| ---: | :--- | :--- |') + $rows + @('')
            [System.IO.File]::WriteAllText($mdPath, ($lines -join "`n"), $utf8)

            $warnings = @()
            if ($r.stoppedEarly) { $warnings += "Stopped early: $($r.stoppedEarly.error)" }
            if ($r.unavailable) {
                $plural = if ($r.unavailable -eq 1) { '' } else { 's' }
                $warnings += "$($r.unavailable) video$plural in the playlist: private or deleted."
            }
            if ($Json) {
                $titleOut = if ($name) { $name } else { $null }
                $counts = [ordered]@{ total = $r.total; imported = $r.imported; skipped = $r.skipped; failed = $r.failed; notAttempted = $r.notAttempted }
                Write-Output ([ordered]@{ ok = $true; markdown = $mdPath; bundle = $playlistDir; title = $titleOut; playlist = $counts; videos = $videos; warnings = $warnings } | ConvertTo-Json -Compress -Depth 5)
            }
            else {
                foreach ($w in $warnings) { [Console]::Error.WriteLine("warning: $w") }
                [Console]::Error.WriteLine("Playlist: $summary")
                if ($r.failed -or $r.stoppedEarly) { [Console]::Error.WriteLine('Run the same command again to retry; finished videos are skipped.') }
                Write-Output $mdPath
            }
            return 0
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
        $rel = Get-RelativePath (Split-Path -Parent $mdPath) ($bundle.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar)
        if (-not $rel) { $rel = '.' }
        $relink = {
            param([string]$p)
            if ($p -match '^([a-zA-Z][a-zA-Z0-9+.-]*:|/|#)') { return $p }
            return "$rel/$p"
        }
        $out = [regex]::Replace($arec, '\]\(([^)\s]+)\)', [System.Text.RegularExpressions.MatchEvaluator] { param($m) '](' + (& $relink $m.Groups[1].Value) + ')' })
        $out = [regex]::Replace($out, '("frame_url":\s*")([^"]+)(")', [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Groups[1].Value + (& $relink $m.Groups[2].Value) + $m.Groups[3].Value })
        [System.IO.File]::WriteAllText($mdPath, $out, $utf8)

        $framesDir = Join-Path $bundle 'frames'
        $frames = if (Test-Path -LiteralPath $framesDir) { @(Get-ChildItem -LiteralPath $framesDir -File | Where-Object { $_.Extension -match '^\.(jpe?g|png|webp)$' }).Count } else { 0 }
        $warnings = @()
        if ($r.warnings) { foreach ($w in $r.warnings) { $warnings += $(if ($w -is [string]) { $w } elseif ($w.error) { [string]$w.error } else { ($w | ConvertTo-Json -Compress) }) } }

        if ($Json) {
            $titleOut = if ($docTitle) { $docTitle } else { $null }
            Write-Output ([ordered]@{ ok = $true; markdown = $mdPath; bundle = $bundle; title = $titleOut; frames = $frames; warnings = $warnings } | ConvertTo-Json -Compress)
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
        if (Test-FinishedWork) {
            Move-Item -LiteralPath $staging -Destination $recovered
            [Console]::Error.WriteLine("video-to-markdown: the conversion itself worked, so its files were kept in $recovered")
        }
        elseif (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# The function's output is the result lines, then the exit code last.
$results = @(Invoke-VideoToMarkdown -Source $Source -Md $Md -Output $Output -Title $Title -Language $Language -Transcript $Transcript `
        -Playlist $Playlist.IsPresent -Limit $Limit -Force $Force.IsPresent -Json $Json.IsPresent -Help $Help.IsPresent -Version $Version.IsPresent)
$exitCode = [int]$results[-1]
if ($results.Count -gt 1) { $results[0..($results.Count - 2)] | ForEach-Object { Write-Output $_ } }

# Exit only when run as a script file; code run through [scriptblock]::Create
# or dot-sourcing shares your session, and exit would close it.
$ranFromFile = [bool]${function:Invoke-VideoToMarkdown}.File
if ($ranFromFile -and $MyInvocation.InvocationName -ne '.') { exit $exitCode }
