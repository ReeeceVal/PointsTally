<#
The friends' kit installer (ROADMAP #042): one small window that finds a Garmin watch plugged in
over USB, copies the Tally.prg (TallyWidget.prg on a vivoactive 4) built for its model into
GARMIN\Apps, checks the copy, turns
logging on, and says "Done. Unplug the watch now."

Install-Tally.cmd at the kit's root starts it; it lives in the kit's kit\ folder beside
Kit.psm1 (the words and the model lookup), Watch.psm1 (the USB steps, shared with
Deploy-Watch), models.json and version.txt. Only what ships with Windows is used: PowerShell 5.1
and WinForms, no admin rights.

Every failure shows one of the problem screens in Kit.psm1, offers Try again, never closes the
window by itself, and saves "Tally install report.txt" to the Desktop. Anything unexpected is
problem 10, so no raw error ever reaches the screen.

On a locked PC (problem 11) it stops before anything else, so nothing above the language-mode
check may call a .NET method: the param defaults and that check are all that run first.

    install.ps1 -Show 4        draw problem 4's screen without a watch (1-11, ready, installing, done)
#>
# The analyzer doesn't see parameters used only inside functions and event handlers.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'KitRoot', Justification = 'Used in Search-WatchOnce and Install-Tally.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HideConsole', Justification = 'Used in the Shown handler.')]
param(
    # Draw one screen with made-up details and no watch, for review and the how-to's pictures:
    # a problem number (1-11), or ready, installing or done.
    [string]$Show = '',
    # The unzipped kit's folder: the one above kit\.
    [string]$KitRoot = (Split-Path $PSScriptRoot -Parent),
    # Set by Install-Tally.cmd: hide its console once the window is up.
    [switch]$HideConsole,
    # Where the report goes: the Desktop (when empty), or a test folder.
    [string]$ReportDir = ''
)
# A locked PC (Constrained Language Mode, from a school's or employer's policy or Smart App
# Control) can't open the window or reach the watch. Install-Tally.cmd shows problem 11.
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { exit 11 }
$ErrorActionPreference = 'Stop'
if (-not $ReportDir) { $ReportDir = [Environment]::GetFolderPath('Desktop') }

try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
} catch {
    # The .cmd sees the exit code and shows problem 9 in its console.
    exit 9
}
# An error inside one of the window's handlers never reaches the catch around ShowDialog: WinForms
# takes it, and would show its own raw error box. The handler that turns it into problem 10 is
# added below; this mode has to be set before the window exists.
[Windows.Forms.Application]::SetUnhandledExceptionMode([Windows.Forms.UnhandledExceptionMode]::CatchException)
Import-Module (Join-Path $PSScriptRoot 'Kit.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Watch.psm1') -Force

$Staging = Join-Path $env:TEMP 'Tally-install'
$Version = 'dev'
try { $Version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'version.txt') -TotalCount 1).Trim() } catch { $Version = 'dev' }
# Without its models the kit can only say it doesn't know the watch (problem 4), or problem 1.
$Models = @()
try { $Models = @(Read-KitModelList (Join-Path $PSScriptRoot 'models.json')) } catch { $Models = @() }

# What the last search found, for the Install button and the report.
$Found = @{ Garmin = $null; Model = $null; ModelRead = ''; Names = @() }
$Busy = $false
$Searching = $false

# --- The window -------------------------------------------------------------------------------

$form = New-Object Windows.Forms.Form
$form.Text = 'Install Tally'
$form.ClientSize = New-Object Drawing.Size 500, 420
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.BackColor = [Drawing.Color]::White
$form.Font = New-Object Drawing.Font 'Segoe UI', 10

function New-Label([int]$Y, [int]$Height, [float]$Size, [string]$Style = 'Regular') {
    $label = New-Object Windows.Forms.Label
    $label.Location = New-Object Drawing.Point 28, $Y
    $label.Size = New-Object Drawing.Size 444, $Height
    $label.Font = New-Object Drawing.Font 'Segoe UI', $Size, ([Drawing.FontStyle]$Style)
    $form.Controls.Add($label)
    return $label
}

$lblKit = New-Label 14 20 9
$lblKit.ForeColor = [Drawing.Color]::Gray
$lblKit.Text = "Tally for Garmin watches  -  kit $Version"
$lblHead = New-Label 42 70 17 'Bold'
$lblBody = New-Label 116 150 11
$lblProblem = New-Label 270 40 20 'Bold'
$lblProblem.ForeColor = [Drawing.Color]::FromArgb(192, 80, 0)
$lblStuck = New-Label 312 40 9
$lblStuck.ForeColor = [Drawing.Color]::DimGray

$btnMain = New-Object Windows.Forms.Button
$btnMain.Location = New-Object Drawing.Point 312, 362
$btnMain.Size = New-Object Drawing.Size 160, 42
$btnMain.Font = New-Object Drawing.Font 'Segoe UI', 12, ([Drawing.FontStyle]::Bold)
$form.Controls.Add($btnMain)
$form.AcceptButton = $btnMain
$btnClose = New-Object Windows.Forms.Button
$btnClose.Location = New-Object Drawing.Point 28, 362
$btnClose.Size = New-Object Drawing.Size 110, 42
$btnClose.Text = 'Close'
$btnClose.Add_Click({ $form.Close() })
$form.Controls.Add($btnClose)

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 2000

# What the main button does now: 'install', 'retry' or nothing.
$script:MainAction = ''

function Set-Screen([string]$Head, [string[]]$Lines, [int]$Problem = 0, [string]$Button = '', [float]$HeadSize = 17) {
    $lblHead.Font = New-Object Drawing.Font 'Segoe UI', $HeadSize, ([Drawing.FontStyle]::Bold)
    $lblHead.Text = $Head
    $lblBody.Text = ($Lines -join "`r`n`r`n")
    $lblProblem.Text = if ($Problem -gt 0) { "Problem $Problem" } else { '' }
    $lblStuck.Text = if ($Problem -gt 0) { $StillStuck } else { '' }
    $script:MainAction = $Button
    $btnMain.Visible = $Button -ne ''
    $btnMain.Text = if ($Button -eq 'install') { 'Install' } else { 'Try again' }
    $btnMain.Enabled = $true
    $btnClose.Enabled = $true
    Update-Layout
    $form.Refresh()
}

# Each part as tall as its words, and the window as tall as its parts, so no line is cut off.
function Update-Layout {
    $y = $lblHead.Top
    foreach ($label in $lblHead, $lblBody, $lblProblem, $lblStuck) {
        $label.Top = $y
        if ($label.Text) {
            $size = [Windows.Forms.TextRenderer]::MeasureText($label.Text, $label.Font,
                (New-Object Drawing.Size $label.Width, 2000), [Windows.Forms.TextFormatFlags]::WordBreak)
            $label.Height = $size.Height + 4
            $y += $label.Height + 12
        } else {
            $label.Height = 0
        }
    }
    $btnMain.Top = $y + 8
    $btnClose.Top = $y + 8
    $form.ClientSize = New-Object Drawing.Size $form.ClientSize.Width, ($y + 8 + $btnMain.Height + 20)
}

function Show-Problem([int]$Number, [string[]]$Extra = @()) {
    $p = Get-Problem $Number
    $lines = @($Extra)
    $i = 1
    foreach ($step in $p.Steps) { $lines += "$i.  $step"; $i++ }
    Set-Screen $p.Headline $lines $Number 'retry'
}

function Get-WindowsVersion {
    try {
        $v = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        return "$($v.ProductName) $($v.DisplayVersion) (build $($v.CurrentBuild))"
    } catch {
        return [Environment]::OSVersion.VersionString
    }
}

function Save-Report([int]$Number, [string]$Step, [string]$ErrorText) {
    try {
        $text = Format-InstallReport @{
            'Time' = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            'Problem' = $Number
            'Step' = $Step
            'Kit version' = $Version
            'Windows' = (Get-WindowsVersion)
            'What Windows can see' = $Found.Names
            'Watch model read' = $Found.ModelRead
            'Error' = $ErrorText
        }
        [IO.File]::WriteAllText((Join-Path $ReportDir $ReportName), $text, (New-Object Text.UTF8Encoding $false))
    } catch {
        # A report that can't be saved mustn't hide the problem screen.
        Write-Verbose "No report: $($_.Exception.Message)"
    }
}

function Fail([int]$Number, [string]$Step, [string]$ErrorText, [string[]]$Extra = @()) {
    Save-Report $Number $Step $ErrorText
    Show-Problem $Number $Extra
}

function Get-SeenLine {
    $names = @($Found.Names | Where-Object { $_ })
    if ($names.Count -eq 0) { return "I can't see anything plugged in." }
    return "I can see: " + ($names -join ', ')
}

function Get-KitList {
    return 'This kit is for: ' + (($Models | ForEach-Object { $_.name }) -join ', ') + '.'
}

# --- The steps --------------------------------------------------------------------------------

# Looks for the watch and shows what it found: the ready screen, or problem 2, 3 or 4. Problem 2
# keeps looking, and carries on by itself once a watch appears.
function Search-Watch {
    $timer.Stop()
    # Reading the model waits with DoEvents, so a click on the last screen's Try again would
    # start a second search inside this one and empty the staging folder it is reading from.
    # For the same reason it can't be closed mid-search: the search would carry on drawing into a
    # window that's gone.
    if ($script:Searching) { return }
    $script:Searching = $true
    $script:Busy = $true
    $btnMain.Enabled = $false
    $btnClose.Enabled = $false
    try {
        Search-WatchOnce
    } finally {
        $script:Searching = $false
        $script:Busy = $false
        $btnMain.Enabled = $true
        $btnClose.Enabled = $true
    }
}

function Search-WatchOnce {
    $step = 'find'
    try {
        if (-not (Test-KitUnzipped $KitRoot)) {
            Fail 1 'start' "Kit folder: $KitRoot"
            return
        }
        $Found.Names = Get-DeviceNameList
        $garmins = @(Find-GarminDeviceList)
        if ($garmins.Count -eq 0) {
            if ($lblProblem.Text -ne 'Problem 2') {
                Save-Report 2 $step 'No Garmin found'
            }
            Show-Problem 2 @((Get-SeenLine), 'I keep looking, and carry on by myself when your watch appears.')
            $timer.Start()
            return
        }
        if ($garmins.Count -gt 1) {
            Fail 3 $step ("Garmins: " + (($garmins | ForEach-Object { $_.Name }) -join ', '))
            return
        }
        $g = $garmins[0]
        $step = 'read model'
        $read = Read-WatchModel $g.Garmin $Staging
        $Found.ModelRead = if ($read) { "$($read.Description) ($($read.PartNumber)), shown as $($g.Name)" } else { "shown as $($g.Name), no model file" }
        $part = if ($read) { $read.PartNumber } else { '' }
        $desc = if ($read) { $read.Description } else { '' }
        $model = Find-KitModel $Models $part @($desc, $g.Name)
        if (-not $model) {
            $shown = if ($desc) { $desc } else { $g.Name }
            Fail 4 $step "Not in the kit: $($Found.ModelRead)" @("Your watch says it is: $shown", (Get-KitList))
            return
        }
        $Found.Garmin = $g.Garmin
        $Found.Model = $model
        Set-Screen "Found your $($model.name)" @(
            'Click Install. It takes about a minute.',
            'Keep the watch plugged in until this window says Done.') 0 'install'
    } catch {
        $n = Get-KitProblem $_
        if ($n -eq 0) { $n = 10 }
        Fail $n $step $_.Exception.ToString()
    }
}

function Install-Tally {
    $script:Busy = $true
    $btnMain.Enabled = $false
    $btnClose.Enabled = $false
    $step = 'install'
    try {
        $model = $Found.Model
        $app = Get-KitApp $model
        Set-Screen 'Installing...' @("Copying $($app.Name) to your $($model.name).", 'Keep the watch plugged in.')
        $btnMain.Visible = $false
        $btnClose.Enabled = $false
        $prg = Join-Path $KitRoot "watches\$($model.folder)\$($app.Prg)"
        if (-not (Test-Path -LiteralPath $prg)) {
            $script:Busy = $false
            Fail 1 $step "Missing: $prg"
            return
        }
        $step = 'open'
        $apps = Get-SubFolder $Found.Garmin 'Apps'
        $step = 'move aside'
        $moved = Move-OldCopy $apps $app.Prg $Staging
        if ($moved) { Remove-Item -LiteralPath $moved -Force -ErrorAction SilentlyContinue }
        $step = 'copy'
        Copy-ToWatch $apps $prg $Staging
        $step = 'log'
        # On a watch that had the app under its old name, the log is ReconSpike.TXT (#032).
        $lines = @("Your watch installs $($app.Name) by itself, within a minute of unplugging.",
                   "Then, on the watch: $($model.glanceStep)")
        # Tally works without its log, so this isn't a problem screen, but its report and a line
        # on Done say so: otherwise the friend's log pulls would just come back empty.
        if ((New-WatchLog $apps $app.Log $app.LogPatterns $Staging) -eq 'failed') {
            Save-Report 0 $step "Couldn't create $($app.Log) in GARMIN\Apps\LOGS, so $($app.Name) won't log."
            $lines += "$($app.Name) works, but couldn't turn on its notes for me: if you can, send me the file `"$ReportName`" from your Desktop."
        }
        $script:Busy = $false
        Set-Screen 'Done. Unplug the watch now.' $lines 0 '' 22
        $btnClose.Enabled = $true
    } catch {
        $script:Busy = $false
        $n = Get-KitProblem $_
        if ($n -eq 0) { $n = 10 }
        Fail $n $step $_.Exception.ToString()
    }
}

# --- Showing a screen without a watch (-Show) -------------------------------------------------

function Show-Sample([string]$Which) {
    $sample = $Models | Select-Object -First 1
    switch -Regex ($Which) {
        '^ready$' { Set-Screen "Found your $($sample.name)" @('Click Install. It takes about a minute.', 'Keep the watch plugged in until this window says Done.') 0 'install'; break }
        '^installing$' { Set-Screen 'Installing...' @("Copying $((Get-KitApp $sample).Name) to your $($sample.name).", 'Keep the watch plugged in.'); $btnMain.Visible = $false; break }
        '^done$' { Set-Screen 'Done. Unplug the watch now.' @("Your watch installs $((Get-KitApp $sample).Name) by itself, within a minute of unplugging.", "Then, on the watch: $($sample.glanceStep)") 0 '' 22; break }
        '^2$' { $Found.Names = @('iPhone'); Show-Problem 2 @((Get-SeenLine), 'I keep looking, and carry on by myself when your watch appears.'); break }
        '^4$' { Show-Problem 4 @('Your watch says it is: Forerunner 255', (Get-KitList)); break }
        '^([1-9]|1[01])$' { Show-Problem ([int]$Which); break }
        default { throw "-Show takes 1 to 11, ready, installing or done, not '$Which'." }
    }
}

# --- Start ------------------------------------------------------------------------------------

$btnMain.Add_Click({
    if ($Show) { return }
    if ($script:MainAction -eq 'install') { Install-Tally } else { Search-Watch }
})
$timer.Add_Tick({ Search-Watch })
# No closing mid-copy: a half-copied app is what problem 7 is for, not a closed window.
$form.Add_FormClosing({ if ($script:Busy) { $_.Cancel = $true } })
$form.Add_Shown({
    # Never with -Show: run from a terminal, the console is the developer's own.
    if ($HideConsole -and -not $Show) {
        try {
            Add-Type -Name Console -Namespace Tally -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr window, int how);
'@
            [Tally.Console]::ShowWindow([Tally.Console]::GetConsoleWindow(), 0) | Out-Null
        } catch {
            # Where Windows forbids it, the console just stays open behind the window.
            Write-Verbose "Console left open: $($_.Exception.Message)"
        }
    }
    $form.Activate()
    if ($Show) { return }
    Set-Screen 'Looking for your watch...' @('This takes a few seconds.')
    Search-Watch
})

# An error that escapes a handler: problem 10 on the window, or in a message box if the window
# can't show it. Either way the window can be closed again.
[Windows.Forms.Application]::add_ThreadException({
    $text = $_.Exception.ToString()
    $script:Busy = $false
    $script:Searching = $false
    $timer.Stop()
    try {
        Fail 10 'window' $text
    } catch {
        Save-Report 10 'window' $text
        [void][Windows.Forms.MessageBox]::Show(
            "Something unexpected happened.`r`n`r`nProblem 10`r`n`r`n$StillStuck", 'Install Tally')
        $form.Close()
    }
})
Set-WaitHook { [Windows.Forms.Application]::DoEvents() }
try {
    if ($Show) { Show-Sample $Show }
    [void]$form.ShowDialog()
} catch {
    # Anything that escapes the steps: problem 10, still never a raw error on screen.
    Save-Report 10 'window' $_.Exception.ToString()
    [void][Windows.Forms.MessageBox]::Show(
        "Something unexpected happened.`r`n`r`nProblem 10`r`n`r`n$StillStuck", 'Install Tally')
}
exit 0
