# A plain request for web.ps1, without a browser (what a browser file must give: see web.ps1). Good for a data service (JSON),
# and for simple pages. It is used when an address is for data, and when no browser is installed. It cannot show a page to you.
function Get-PlainPage([string]$Url) {
    # Each redirect is checked before it is followed: also a request that nobody reads can change something on a device at home.
    $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()   # some sites send you in circles without their cookie
    for ($hop = 0; ; $hop++) {
        $r = Invoke-WebRequest -Uri $Url -WebSession $session -TimeoutSec 90 -SkipHttpErrorCheck -MaximumRedirection 0 -ErrorAction SilentlyContinue
        $to = $r.Headers['Location'] | Select-Object -First 1
        if ([int]$r.StatusCode -notin 301, 302, 303, 307, 308 -or -not $to) { break }
        if ($hop -ge 5) { throw 'the page sends the browser on too many times' }
        $next = [uri]::new([uri]$Url, [string]$to)
        if (-not (Test-WebAddress $next.AbsoluteUri) -or ($next.Scheme -eq 'http' -and $Url -like 'https:*')) { throw 'the page sent the browser to an address that is not public, or not safe.' }
        $Url = $next.AbsoluteUri
    }
    $bytes = $r.RawContentStream.ToArray()
    $kind = [string]($r.Headers['Content-Type'] | Select-Object -First 1)
    if ($kind -and $kind -notmatch 'text|json|xml|javascript|yaml|csv') { throw ('this is not text but ' + $kind.Split(';')[0]) }
    $text = [Text.Encoding]::UTF8.GetString($bytes)
    $title = ''
    if ($kind -match 'html' -or $text -match '\A\s*<(!doctype|html)') {
        # A page can be made so that such a search takes minutes: it is given up after 10 seconds.
        $limit = [timespan]::FromSeconds(10)
        $title = [Net.WebUtility]::HtmlDecode([regex]::Match($text, '(?is)<title[^>]*>(.*?)</title>', 'None', $limit).Groups[1].Value).Trim()
        $main = [regex]::Match($text, '(?is)<main\b.*</main>', 'None', $limit)
        if ($main.Success -and $main.Length -gt 500) { $text = $main.Value }
        $text = [regex]::Replace($text, '(?is)<(script|style|noscript|svg|head|nav|footer)\b.*?</\1>', ' ', 'None', $limit)
        $text = [regex]::Replace($text, '(?is)<!--.*?-->', ' ', 'None', $limit)
        $text = [regex]::Replace($text, '(?i)<(br|/p|/div|/li|/tr|/h[1-6]|/section)\b[^>]*>', "`n", 'None', $limit)
        $text = [regex]::Replace($text, '(?s)<[^>]+>', ' ', 'None', $limit)
        $text = [Net.WebUtility]::HtmlDecode($text) -replace '[ \t\u00A0]+', ' ' -replace ' ?\r?\n[\s]*', "`n"
    }
    return @{ url = [string]$r.BaseResponse.RequestMessage.RequestUri; title = $title; status = [int]$r.StatusCode; text = $text.Trim() }
}

$WebBrowsers['plain'] = @{
    Installed = { $true }
    Open      = { param($url) Get-PlainPage $url }
    Read      = $null
    Show      = $null
    Stop      = { }
}
