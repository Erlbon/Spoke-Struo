# Playwright CLI for web.ps1 (what a browser file must give: see web.ps1). Measured with version 0.1.27.
# It drives the Edge that comes with Windows, in a profile of its own. It is not part of Struo: npm install -g @playwright/cli
# It stops by itself after 10 minutes without work.
$script:PwProfile = Join-Path (Get-WebFolder) 'playwright-profile'

function Invoke-Pw {
    # Runs in the web folder: it writes its page files where it runs.
    Push-Location (Get-WebFolder)
    try {
        $exe = (Get-Command playwright-cli -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        $o = & $exe '-s=struo' @args 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { throw ('Playwright: ' + $o.Trim().Split("`n")[0]) }
        return $o
    } finally { Pop-Location }
}

function Open-Pw([string]$Url, [switch]$Window) {
    # The address goes in through a script, not the command line: playwright-cli is a .cmd file, and cmd would act on an & in it.
    $a = @('open', 'about:blank', "--browser=$(if ($script:WebSettings.playwrightBrowser) { $script:WebSettings.playwrightBrowser } else { 'msedge' })", '--persistent', "--profile=$script:PwProfile", '--idle-timeout=600000')
    if ($Window) { $a += '--headed' }
    # Started through Windows' shell, so that the browser it leaves running does not hold on to the output of the AI tool that asked:
    # that tool would wait for it. The arguments are fixed ones, never an address.
    $exe = (Get-Command playwright-cli -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $p = Start-Process -FilePath $exe -ArgumentList ((@('-s=struo') + $a | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }) -join ' ') -WorkingDirectory (Get-WebFolder) -WindowStyle Hidden -PassThru
    if (-not $p.WaitForExit(60000)) { $p | Stop-Process -Force; throw 'Playwright did not start in 60 seconds' }
    if ($p.ExitCode -ne 0) { throw "Playwright could not open the browser (exit code $($p.ExitCode))" }
    Move-Pw $Url
}

function Move-Pw([string]$Url) {
    $file = Join-Path (Get-WebFolder) 'playwright-goto.js'
    [IO.File]::WriteAllText($file, 'async page => { await page.goto(' + ($Url | ConvertTo-Json) + ', { waitUntil: "domcontentloaded" }); await page.waitForLoadState("networkidle", { timeout: 4000 }).catch(() => {}); }')
    $null = Invoke-Pw run-code '--filename=playwright-goto.js'
}

function Read-PwPage {
    $file = Join-Path (Get-WebFolder) 'playwright-read.js'
    [IO.File]::WriteAllText($file, 'async page => { const r = await page.evaluate(() => { const m = document.querySelector("main,article,[role=main]"); const t = m && m.innerText.length > 200 ? m.innerText : document.body.innerText; const e = performance.getEntriesByType("navigation")[0]; return { url: location.href, title: document.title, status: e && e.responseStatus || null, text: t }; }); return JSON.stringify(r); }')
    $o = Invoke-Pw --raw run-code '--filename=playwright-read.js'
    $j = ConvertFrom-JsonText $o.Trim()
    if ($j -is [string]) { $j = ConvertFrom-JsonText $j }
    return @{ url = [string]$j.url; title = [string]$j.title; status = $j.status; text = [string]$j.text }
}

$WebBrowsers['playwright'] = @{
    Installed = { [bool](Get-Command playwright-cli -CommandType Application -ErrorAction SilentlyContinue) }
    Open      = { param($url) try { Move-Pw $url } catch { Open-Pw $url }; Read-PwPage }
    Read      = { Read-PwPage }
    Show      = { $u = (Read-PwPage).url; try { $null = Invoke-Pw close } catch { }; Open-Pw $u -Window }
    Stop      = { try { $null = Invoke-Pw close } catch { } }
}
