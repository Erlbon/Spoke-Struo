# A plain request for web.ps1, without a browser (what a browser file must give: see web.ps1). Good for a data service (JSON),
# and for simple pages. It is used when an address is for data, and when no browser is installed. It cannot show a page to you.
function Get-PlainPage([string]$Url) {
    $r = Invoke-WebRequest -Uri $Url -TimeoutSec 90 -SkipHttpErrorCheck -MaximumRedirection 5
    $bytes = $r.RawContentStream.ToArray()
    $kind = [string]($r.Headers['Content-Type'] | Select-Object -First 1)
    if ($kind -and $kind -notmatch 'text|json|xml|javascript|yaml|csv') { throw ('this is not text but ' + $kind.Split(';')[0]) }
    $text = [Text.Encoding]::UTF8.GetString($bytes)
    $title = ''
    if ($kind -match 'html' -or $text -match '\A\s*<(!doctype|html)') {
        if ($text -match '(?is)<title[^>]*>(.*?)</title>') { $title = [Net.WebUtility]::HtmlDecode($Matches[1]).Trim() }
        $main = [regex]::Match($text, '(?is)<main\b.*</main>')
        if ($main.Success -and $main.Length -gt 500) { $text = $main.Value }
        $text = $text -replace '(?is)<(script|style|noscript|svg|head|nav|footer)\b.*?</\1>', ' ' -replace '(?is)<!--.*?-->', ' '
        $text = $text -replace '(?i)<(br|/p|/div|/li|/tr|/h[1-6]|/section)\b[^>]*>', "`n" -replace '(?s)<[^>]+>', ' '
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
