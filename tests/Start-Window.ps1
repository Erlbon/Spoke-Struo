# Opens Struo's window in Norwegian, looks for the Norwegian texts and takes a picture of each part.
# It uses a data folder of its own, so your own settings are not touched.
param(
    [Parameter(Mandatory)][string]$Exe,
    [Parameter(Mandatory)][string]$Pictures
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms

Add-Type -Namespace Test -Name User32 -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr dialog, int id);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);'
$Exe = (Resolve-Path $Exe).Path
$Pictures = (New-Item -ItemType Directory -Force $Pictures).FullName
$data = Join-Path ([IO.Path]::GetTempPath()) "struo-$([guid]::NewGuid().ToString('N'))"
$start = [Diagnostics.ProcessStartInfo]::new($Exe)
$start.UseShellExecute = $false
$start.Environment['STRUO_HOME'] = $data
$start.Environment['STRUO_LANGUAGE'] = 'nb'

$auto = [System.Windows.Automation.AutomationElement]
$tree = [System.Windows.Automation.TreeScope]
function Named([string]$name) { [System.Windows.Automation.PropertyCondition]::new($auto::NameProperty, $name) }
function Find-Text($window, [string]$name) {
    for ($i = 0; $i -lt 40; $i++) {
        $found = $window.FindFirst($tree::Descendants, (Named $name))
        if ($found) { return $found }
        Start-Sleep -Milliseconds 500
    }
    throw "The window does not show '$name'"
}
function Save-Screen([string]$name) {
    Start-Sleep -Seconds 2
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $picture = [System.Drawing.Bitmap]::new($b.Width, $b.Height)
    $g = [System.Drawing.Graphics]::FromImage($picture)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $picture.Save((Join-Path $Pictures "$name.png"))
    $g.Dispose(); $picture.Dispose()
}

$struo = [Diagnostics.Process]::Start($start)
try {
    for ($i = 0; $i -lt 60 -and $struo.MainWindowHandle -eq 0; $i++) {
        if ($struo.HasExited) { throw "Struo ended with code $($struo.ExitCode)" }
        Start-Sleep -Milliseconds 500; $struo.Refresh()
    }
    if ($struo.MainWindowHandle -eq 0) { throw 'Struo opened no window' }
    $window = $auto::FromHandle($struo.MainWindowHandle)

    foreach ($text in 'Kopier forespørsel', 'Mapper ▾', 'Vis i mappe', 'Hold øverst') { $null = Find-Text $window $text }
    Save-Screen 'pictures-tab'

    $tab = $window.FindFirst($tree::Descendants, [System.Windows.Automation.AndCondition]::new((Named 'Terminal'),
        [System.Windows.Automation.PropertyCondition]::new($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::TabItem)))
    if (-not $tab) { throw 'There is no Terminal tab' }
    $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    foreach ($text in 'Del mot høyre', 'Del nedover', 'Lukk rute', 'Mappe:') { $null = Find-Text $window $text }
    Save-Screen 'terminal-tab'

    (Find-Text $window 'Om').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    $about = Find-Text $auto::RootElement.FindFirst($tree::Children,
        [System.Windows.Automation.PropertyCondition]::new($auto::ProcessIdProperty, $struo.Id)) 'Send tilbakemelding...'
    Save-Screen 'about-window'
    'The window, both tabs and About are in Norwegian.'

    # Closing: Struo asks when the user has opened a program. Cancel keeps the window, OK closes it.
    $window.FindFirst($tree::Descendants, [System.Windows.Automation.AndCondition]::new((Named 'PowerShell'),
        [System.Windows.Automation.PropertyCondition]::new($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button))).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Seconds 3
    function Answer-Question([string]$button) {
        $null = $struo.CloseMainWindow()
        for ($i = 0; $i -lt 20; $i++) {
            Start-Sleep -Milliseconds 500
            $question = $auto::RootElement.FindFirst($tree::Descendants, [System.Windows.Automation.AndCondition]::new((Named 'Lukk Struo'),
                [System.Windows.Automation.PropertyCondition]::new($auto::ProcessIdProperty, $struo.Id)))
            if ($question) { break }
        }
        if (-not $question) { throw 'Struo did not ask before it closed' }
        Save-Screen "close-question-$button"
        # Windows' own message box: its buttons have the numbers 1 (OK) and 2 (Cancel). 0xF5 is a click.
        $id = @{ cancel = 2; ok = 1 }[$button]
        $null = [Test.User32]::PostMessage([Test.User32]::GetDlgItem([IntPtr]$question.Current.NativeWindowHandle, $id), 0xF5, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    Answer-Question 'cancel'
    if ($struo.WaitForExit(3000)) { throw 'Struo closed after Cancel' }
    Answer-Question 'ok'
    if (-not $struo.WaitForExit(15000)) { throw 'Struo did not close after OK' }

    # The PowerShell that the Terminal tab opens by itself, not used: no question.
    $struo = [Diagnostics.Process]::Start($start)
    for ($i = 0; $i -lt 60 -and $struo.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 500; $struo.Refresh() }
    $window = $auto::FromHandle($struo.MainWindowHandle)
    $tab = $window.FindFirst($tree::Descendants, [System.Windows.Automation.AndCondition]::new((Named 'Terminal'),
        [System.Windows.Automation.PropertyCondition]::new($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::TabItem)))
    $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Start-Sleep -Seconds 4
    $null = $struo.CloseMainWindow()
    if (-not $struo.WaitForExit(15000)) { throw 'Struo asked, or did not close, with only its own unused PowerShell open' }
    'Struo asks before it ends programs, and only then.'

    # A picture is dragged with the mouse from the list, over the Terminal tab, to the terminal.
    $inbox = (New-Item -ItemType Directory -Force (Join-Path $data 'my pictures')).FullName
    $file = Join-Path $inbox 'cat one.png'
    $b = [System.Drawing.Bitmap]::new(64, 64); $b.Save($file); $b.Dispose()
    @{ pictures = @{ Inbox = $inbox; Folders = @() } } | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $data 'settings.json')
    $struo = [Diagnostics.Process]::Start($start)
    for ($i = 0; $i -lt 60 -and $struo.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 500; $struo.Refresh() }
    $window = $auto::FromHandle($struo.MainWindowHandle)
    $null = Find-Text $window 'cat one.png'
    Start-Sleep -Seconds 1
    function Find-Kind([string]$kind, [string]$name) {
        $is = [System.Windows.Automation.PropertyCondition]::new($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::$kind)
        $window.FindFirst($tree::Descendants, $(if ($name) { [System.Windows.Automation.AndCondition]::new((Named $name), $is) } else { $is }))
    }
    function Move-Mouse($x, $y) {
        $from = [System.Windows.Forms.Cursor]::Position
        foreach ($n in 1..20) {
            $null = [Test.User32]::SetCursorPos($from.X + ($x - $from.X) * $n / 20, $from.Y + ($y - $from.Y) * $n / 20)
            [Test.User32]::mouse_event(1, 0, 0, 0, [UIntPtr]::Zero)
            Start-Sleep -Milliseconds 25
        }
    }
    $terminal = Find-Kind TabItem 'Terminal'
    # Opened once first, so that its PowerShell is ready, then back to the pictures.
    $terminal.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Start-Sleep -Seconds 4
    (Find-Kind TabItem 'Bilder').GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Start-Sleep -Seconds 1
    $tile = (Find-Kind ListItem).Current.BoundingRectangle
    $header = $terminal.Current.BoundingRectangle
    $all = $window.Current.BoundingRectangle
    Move-Mouse ($tile.X + $tile.Width / 2) ($tile.Y + $tile.Height / 2)
    [Test.User32]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)   # the left button down
    try {
        # Each step waits for the one before it: a busy PC can be slow to start the drag, and slow to open the tab.
        Move-Mouse ($tile.X + $tile.Width / 2 + 12) ($tile.Y + $tile.Height / 2 - 12)   # still on the picture: the drag starts
        Start-Sleep -Seconds 1
        Move-Mouse ($header.X + $header.Width / 2) ($header.Y + $header.Height / 2)
        $selected = [System.Windows.Automation.SelectionItemPattern]::Pattern
        for ($i = 0; $i -lt 20 -and -not $terminal.GetCurrentPattern($selected).Current.IsSelected; $i++) { Start-Sleep -Milliseconds 250 }
        if (-not $terminal.GetCurrentPattern($selected).Current.IsSelected) { throw 'The Terminal tab did not open while the picture was held over it' }
        Move-Mouse ($all.X + $all.Width / 2) ($all.Y + $all.Height / 2)
        Start-Sleep -Seconds 1
    }
    finally { [Test.User32]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }   # and up
    Start-Sleep -Seconds 2
    Save-Screen 'picture-dropped'
    # PowerShell shows the path letter by letter, so look again until all of it is there.
    for ($i = 0; $i -lt 30; $i++) {
        Set-Clipboard 'nothing yet'
        (Find-Kind Button 'Kopier').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()   # no selection: the whole terminal
        Start-Sleep -Seconds 1
        $typed = (Get-Clipboard -Raw) -replace '\r?\n', ''
        if ($typed.Contains("`"$file`"")) { break }
    }
    if (-not $typed.Contains("`"$file`"")) { throw "The terminal does not show the path of the dropped picture: $typed" }
    'A picture dragged to a terminal types its path.'
}
finally {
    Save-Screen 'last'
    if (-not $struo.HasExited) { $struo.Kill($true); $struo.WaitForExit() }
}
