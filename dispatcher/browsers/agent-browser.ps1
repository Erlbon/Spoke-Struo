# agent-browser (Vercel, Apache-2.0) for web.ps1 (what a browser file must give: see web.ps1). Measured with version 0.45.1.
# It drives the Edge that comes with Windows, in a profile of its own. It is not part of Struo: npm install -g agent-browser
$script:AbProfile = Join-Path (Get-WebFolder) 'agent-browser-profile'

function Find-AgentBrowser {
    # The program itself, not the .cmd that npm makes: cmd would act on an & in an address.
    foreach ($c in Get-Command agent-browser -CommandType Application -All -ErrorAction SilentlyContinue) {
        if ($c.Source -like '*.exe') { return $c.Source }
        $exe = Join-Path (Split-Path -Parent $c.Source) 'node_modules\agent-browser\bin\agent-browser-win32-x64.exe'
        if (Test-Path -LiteralPath $exe) { return $exe }
    }
    return $null
}

function Find-Edge {
    foreach ($d in ${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA) {
        if (-not $d) { continue }
        $p = Join-Path $d 'Microsoft\Edge\Application\msedge.exe'
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Invoke-Ab {
    $edge = Find-Edge
    if ($edge) { $env:AGENT_BROWSER_EXECUTABLE_PATH = $edge }
    $o = & (Find-AgentBrowser) --session struo --profile $script:AbProfile @args 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw ('agent-browser: ' + $o.Trim().Split("`n")[0]) }
    return $o.Trim()
}

function Start-Ab([switch]$Window) {
    # The first command leaves a program running. It is started through Windows' shell, so that it does not hold on to the output of
    # the AI tool that asked: that tool would wait for it. The arguments are fixed ones, never an address.
    $edge = Find-Edge
    if ($edge) { $env:AGENT_BROWSER_EXECUTABLE_PATH = $edge }
    $a = "--session struo --profile `"$script:AbProfile`"" + $(if ($Window) { ' --headed' } else { '' }) + ' open about:blank'
    $p = Start-Process -FilePath (Find-AgentBrowser) -ArgumentList $a -WindowStyle Hidden -PassThru
    if (-not $p.WaitForExit(60000)) { $p | Stop-Process -Force; throw 'agent-browser did not start in 60 seconds' }
    if ($p.ExitCode -ne 0) { throw "agent-browser could not open the browser (exit code $($p.ExitCode))" }
}

function Read-AbPage {
    # The main part of the page when it has one; the whole page, with its menus, costs about half as much again.
    $text = try { Invoke-Ab get text main } catch { '' }
    if ($text.Length -lt 200) { $text = Invoke-Ab read }
    return @{ url = (Invoke-Ab get url); title = (Invoke-Ab get title); status = $null; text = $text }
}

$WebBrowsers['agent-browser'] = @{
    Installed = { [bool](Find-AgentBrowser) }
    Open      = { param($url)
        $sessions = & (Find-AgentBrowser) session list 2>&1 | Out-String
        if ($sessions -notmatch '\bstruo\b') { Start-Ab }
        $null = Invoke-Ab open $url
        Read-AbPage }
    Read      = { Read-AbPage }
    Show      = { $u = Invoke-Ab get url; $null = Invoke-Ab close; Start-Ab -Window; $null = Invoke-Ab open $u }
    Stop      = { try { $null = Invoke-Ab close } catch { } }
}
