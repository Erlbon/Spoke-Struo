# What web.ps1, runjob.ps1 and dispatcher.ps1 share about the web tool. Needs common.ps1 and adapters\claude-code.ps1.

function Get-WebFolder {
    $d = Join-Path (Get-StruoHome) 'web'
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    return $d
}

$script:WebSettings = try { ConvertFrom-JsonText ([IO.File]::ReadAllText((Join-Path (Get-WebFolder) 'settings.json'))) } catch { [pscustomobject]@{} }
$WebBrowsers = @{}
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'browsers') -Filter '*.ps1') { . $f.FullName }

function Select-WebBrowser([uri]$Address) {
    # An address that asks for data needs no browser.
    if ($Address -and ($Address.AbsolutePath -match '\.(json|xml|txt|csv|md)$' -or $Address.Query -match '[?&](fo|format|f|output)=(json|xml|yaml|csv)\b' -or $Address.Host -like 'api.*')) { return 'plain' }
    $want = [string]$script:WebSettings.browser
    if ($want -and $WebBrowsers.ContainsKey($want) -and (& $WebBrowsers[$want].Installed)) { return $want }
    foreach ($n in 'hamam', 'agent-browser', 'playwright') { if ($WebBrowsers.ContainsKey($n) -and (& $WebBrowsers[$n].Installed)) { return $n } }
    return 'plain'
}

# A browser that Struo keeps open is ended after 10 minutes without work. Called by every tick; quick when there is nothing to do.
function Stop-IdleWebBrowser([int]$Minutes = 10) {
    $f = Join-Path (Get-WebFolder) 'last-used.txt'
    if (-not (Test-Path -LiteralPath $f) -or (Get-Item -LiteralPath $f).LastWriteTime -gt (Get-Date).AddMinutes(-$Minutes)) { return }
    try { $lock = [IO.File]::Open((Join-Path (Get-WebFolder) 'web.lock'), 'OpenOrCreate', 'ReadWrite', 'None') } catch { return }   # in use: it can be waiting for the user
    try {
        $name = [IO.File]::ReadAllText($f).Trim()
        if ($WebBrowsers.ContainsKey($name)) { $null = & $WebBrowsers[$name].Stop }
        Remove-Item -LiteralPath $f -Force
    } finally { $lock.Dispose() }
}

# A job with allowWeb gets the web tool. Claude Code gets it as a tool of its own, and no other right. agy has no way to add a tool
# for one run, so it is told the command; it can run it only when the job may run commands.
function Add-WebToClaudeArgs([object[]]$JobArgs) {
    $file = Join-Path (Get-WebFolder) 'claude-mcp.json'
    $server = [ordered]@{ command = (Get-OwnPwsh); args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'web.ps1'), '-Mcp'); alwaysLoad = $true }
    [IO.File]::WriteAllText($file, (@{ mcpServers = @{ struo = $server } } | ConvertTo-Json -Depth 6))
    $a = @($JobArgs)
    $i = [array]::IndexOf($a, '--allowedTools')
    if ($i -ge 0 -and $i + 1 -lt $a.Count) { $a[$i + 1] = [string]$a[$i + 1] + ',mcp__struo__web' } else { $a += '--allowedTools', 'mcp__struo__web' }
    return @('--mcp-config', $file) + $a
}
function Add-WebToAgyPrompt([string]$Prompt) {
    return $Prompt + "`n`n(To read a web page, run this command. It prints the page as short text: pwsh -NoProfile -File `"" + (Join-Path $PSScriptRoot 'web.ps1') + "`" -Wait -Url '<address>' [-Find '<words>']. Search for the page with your own search tool first. If the answer starts with NEEDS YOU or REFUSED, do not try that site again.)"
}
