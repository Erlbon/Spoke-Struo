# Hamam Browser for web.ps1 (what a browser file must give: see web.ps1). Measured with version 1.1.2.
# Only its free commands are used. It runs without a window, in a profile of its own ("struo"), on a port of its own, so a Hamam
# that you use yourself is left alone. It is not part of Struo: you install it.
$script:HamamPort = 9347
$script:HamamState = Join-Path (Get-WebFolder) 'hamam.json'

function Find-Hamam {
    if ($script:WebSettings.hamamPath) { if (Test-Path -LiteralPath $script:WebSettings.hamamPath) { return $script:WebSettings.hamamPath } return $null }
    $found = @(Join-Path (Join-Path (Join-Path (Get-StruoHome) 'browsers') 'hamam') 'HamamBrowser.exe')
    $found += @(Get-Command HamamBrowser.exe -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
    if ($IsWindows) {
        $keys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
        foreach ($k in (Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like 'Hamam*' })) {
            if ($k.PSObject.Properties['InstallLocation'] -and $k.InstallLocation) { $found += Join-Path $k.InstallLocation.Trim('"') 'HamamBrowser.exe' }
        }
    }
    return ($found | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1)
}

function Invoke-Hamam([string]$Method, [string]$Path, $Body, [int]$Seconds = 60) {
    $p = @{ Uri = "http://127.0.0.1:$script:HamamPort$Path"; Method = $Method; Headers = @{ Authorization = 'Bearer ' + $script:HamamToken }; TimeoutSec = $Seconds; NoProxy = $true }
    if ($Body) { $p.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Compress)); $p.ContentType = 'application/json' }
    $r = Invoke-WebRequest @p
    return (ConvertFrom-JsonText ([Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())))
}

function Get-HamamProcess {
    # The Hamam that Struo started, or $null. The number alone is not enough: another program can have it by now.
    try { $s = ConvertFrom-JsonText ([IO.File]::ReadAllText($script:HamamState)) } catch { return $null }
    $p = Get-Process -Id $s.pid -ErrorAction SilentlyContinue
    if (-not $p -or $p.ProcessName -ne 'HamamBrowser') { return $null }
    $script:HamamToken = [string]$s.token
    return $p
}

function Start-Hamam {
    if (Get-HamamProcess) { try { $null = Invoke-Hamam GET '/api/status' $null 5; return } catch { Stop-Hamam } }
    $script:HamamToken = [guid]::NewGuid().ToString('N')
    # Started through Windows' shell, so that it does not hold on to the output of the AI tool that asked: that tool would wait for it.
    $p = Start-Process -FilePath (Find-Hamam) -ArgumentList '--mcp', "--api-port=$script:HamamPort", "--api-token=$script:HamamToken", '--headless', '--profile=struo' -WindowStyle Hidden -PassThru
    [IO.File]::WriteAllText($script:HamamState, (@{ pid = $p.Id; token = $script:HamamToken } | ConvertTo-Json -Compress))
    $end = (Get-Date).AddSeconds(45)
    while ($true) {
        Start-Sleep -Milliseconds 200
        try { $null = Invoke-Hamam GET '/api/status' $null 5; return } catch { if ((Get-Date) -gt $end -or $p.HasExited) { throw 'Hamam did not start' } }
    }
}

function Stop-Hamam {
    $p = Get-HamamProcess
    if ($p) { & taskkill.exe /PID $p.Id /T /F *> $null }
    Remove-Item -LiteralPath $script:HamamState -Force -ErrorAction SilentlyContinue
}

function Read-HamamPage {
    $text = ''; $next = 0; $total = 0
    do {
        # Hamam gives 32,000 characters at a time, whatever is asked for, and ends such a part with where the next one starts.
        $offset = $next
        $part = [string](Invoke-Hamam GET "/api/markdown?max_chars=400000&offset=$offset").markdown
        $more = [regex]::Match($part, '\n{0,2}\[\.\.\. (\d+)/(\d+) chars[^\]]*\]\s*\z')
        if ($more.Success) { $part = $part.Substring(0, $more.Index); $next = [int]$more.Groups[1].Value; $total = [int]$more.Groups[2].Value }
        $text += $part
    } while ($next -gt $offset)
    # It starts with "# title" and "> URL: address", which web.ps1 gives by itself.
    $text = $text -replace '\A# [^\n]*\n+> URL: [^\n]*\n+', ''
    # Its Markdown also stops at about 48,000 characters on any page. The page's bare text has the rest.
    if ($total -ge 48000) { $text = [string](Invoke-Hamam POST '/api/extract' @{ selector = 'body'; attribute = 'text'; all = $false }).value }
    $s = Invoke-Hamam GET '/api/status'   # after the text: a page that goes on in between must not pass for the one before it
    return @{ url = [string]$s.url; title = [string]$s.title; status = $null; text = $text }
}

$WebBrowsers['hamam'] = @{
    Installed = { [bool](Find-Hamam) }
    Open      = { param($url) Start-Hamam; $null = Invoke-Hamam POST '/api/navigate' @{ url = $url; waitMs = 500 }; Read-HamamPage }
    Read      = { Read-HamamPage }
    Show      = { $null = Invoke-Hamam POST '/api/pause-for-human' @{ reason = 'Finish the check on this page. The AI tool then goes on.' } }
    Stop      = { Stop-Hamam }
}
