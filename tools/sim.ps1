<#
.SYNOPSIS
    Opens or closes the Connect IQ simulator with PointTally loaded, or runs the tests.

.DESCRIPTION
    open   Builds the field, restarts the simulator and loads the field with its settings.
           -Demo loads a copy (built in %TEMP%) that fakes a live session, so the
           in-activity preview shows without starting an activity or a FIT playback.
    close  Closes the simulator.
    test   Builds the unit tests, runs them in the simulator, then closes it.
    build  Only builds the app's bin\<name>.prg (used by deploy_watch.ps1). The simulator is left alone.
    screens  (glance only) Builds the screens build (tools\screens\) for -Device and captures
           every screen of its tour into tools\screens\bin\<device>\, restarting the simulator
           twice. For looking at other watch models by hand; CI compares one watch per screen type
           (store-screens). Compare a capture with py tools\screens\compare.py --device <id> --new <dir>.

    -Project picks the app: field (default, apps\field), glance (apps\glance, the device
    app with the glance), widget (apps\widget, PointTally Widget for watches without glances,
    ROADMAP #052) or api (apps\api, PointTally API, the Personal API build, api-watch-spike, whose
    -Demo adds a walk that just ended). All three first regenerate the annotated copies of
    the shared rule files (tools\gen_shared.py); see that script for why they exist. For each,
    -Demo seeds Storage with a demo week (tools\glance_demo\GlanceDemo.mc), since the
    simulator has no activity history to rebuild. -Project spike is the old name for glance,
    kept for now. -Device picks another watch model from the app's manifest (the friends' kit
    models, ROADMAP #042, and the store-only ones); the default is the Vivoactive 5, or the vivoactive 4 for the widget.

    "open" always restarts the simulator: on this PC there often isn't enough memory to
    compile while it's running. For the same reason the SDK's monkeyc.bat (which asks
    Java for 1 GB up front) and monkeydo.bat (unbounded heap) are bypassed, and their
    Java classes are called with small heaps.

.EXAMPLE
    ./Sim.cmd open
    ./Sim.cmd open -Demo -DemoHr 140 -DemoMinutes 20
    ./Sim.cmd open -Demo -DemoHr 100 -DemoMinutes 20 -DemoKmh 10
    ./Sim.cmd close
    ./Sim.cmd test
    ./Sim.cmd test -Project glance
    ./Sim.cmd open -Project glance
    ./Sim.cmd open -Project glance -Demo
    ./Sim.cmd open -Project glance -Demo -Device fenix7x
    ./Sim.cmd open -Project widget -Demo -Device vivoactive4s
#>
param(
    [ValidateSet('open', 'close', 'test', 'build', 'screens')]
    [string]$Action = 'open',
    # Which app: the data field (default), the glance app or the widget. 'spike' is the old name for glance.
    [ValidateSet('field', 'glance', 'widget', 'api', 'spike')]
    [string]$Project = 'field',
    [switch]$Demo,
    # The demo's average HR and elapsed time. Max HR is fixed at 190 (age 30).
    [int]$DemoHr = 128,
    [int]$DemoMinutes = 35,
    # The demo's average speed in km/h (0 = no distance, so no speed workout), and its sport
    # as an Activity.SPORT_* value: 1 run, 2 cycling, 5 swimming.
    [double]$DemoKmh = 0,
    [int]$DemoSport = 1,
    # Load what's already in bin\ instead of building.
    [switch]$NoBuild,
    # The watch model to build for and simulate: a product ID from the app's manifest. Other
    # models than the app's default (the Vivoactive 5, or the widget's vivoactive 4) build into
    # bin\<device>\ (and bin\test\<device>\), so bin\<name>.prg is always the build that
    # Deploy-Watch -NoBuild copies.
    [string]$Device = 'vivoactive5'
)

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$Sdk = (Get-Content "$env:APPDATA\Garmin\ConnectIQ\current-sdk.cfg" -Raw).Trim()
$SdkBin = Join-Path $Sdk 'bin'
$Key = Join-Path $HOME '.garmin\developer_key.der'
# Keep each app's .prg file name the same everywhere: the simulator remembers an app by the
# first file name it saw (see AGENTS.md).
if ($Project -eq 'spike') {
    Write-Host '-Project spike is now -Project glance; the old name will go.' -ForegroundColor Yellow
    $Project = 'glance'
}
$IsGlance = $Project -eq 'glance'
$IsWidget = $Project -eq 'widget'
$IsApi = $Project -eq 'api'
# All three compile the generated copies of the rules; the glance app and the widget can seed
# the demo week.
$UsesGlanceSource = $IsGlance -or $IsWidget -or $IsApi
$DefaultDevice = if ($IsWidget) { 'vivoactive4' } else { 'vivoactive5' }
if (-not $PSBoundParameters.ContainsKey('Device')) {
    $Device = $DefaultDevice
}
$ProjectDir = Join-Path $Root "apps\$Project"
$Jungle = Join-Path $ProjectDir 'monkey.jungle'
$PrgName = switch ($Project) { 'glance' { 'Tally.prg' } 'widget' { 'TallyWidget.prg' } 'api' { 'TallyApi.prg' } default { 'PointTally.prg' } }
$DeviceDir = if ($Device -eq $DefaultDevice) { '' } else { "$Device\" }
$Prg = Join-Path $ProjectDir "bin\$DeviceDir$PrgName"
$TestPrg = Join-Path $ProjectDir "bin\test\$DeviceDir$PrgName"
$SettingsDest = 'GARMIN\Settings\' + ($PrgName -replace '\.prg$', '').ToUpper() + '-settings.json'
# Small-footprint JVM: serial GC and the quick JIT only. If Java still runs out of
# memory, its crash files go to %TEMP% rather than the repo root.
$JvmLean = @('-XX:+UseSerialGC', '-XX:TieredStopAtLevel=1',
    "-XX:ErrorFile=$env:TEMP\pointtally_hs_err_%p.log", "-XX:ReplayDataFile=$env:TEMP\pointtally_replay_%p.log")

#! The glance app and the widget compile generated copies of shared\source\*.mc, so they are
#! refreshed before every build of either. Nothing to do for the field, which compiles
#! shared\source directly.
function Update-GeneratedShared {
    if (-not $UsesGlanceSource) {
        return
    }
    & py (Join-Path $PSScriptRoot 'gen_shared.py') | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not generate the glance app''s copies of the shared rule files.'
    }
}

function Invoke-Compiler([string]$Jungle, [string]$Out, [string[]]$Extra = @()) {
    Update-GeneratedShared
    Write-Host "Building $Out ..."
    & java -Xms32m -Xmx384m @JvmLean '-Dfile.encoding=UTF-8' -cp "$SdkBin\monkeybrains.jar" com.garmin.monkeybrains.Monkeybrains `
        -f $Jungle -d $Device -y $Key -l 3 @Extra -o $Out | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Host 'If that was "insufficient memory", close some apps (the VS Code Monkey C extension runs its own Java) and try again.' -ForegroundColor Yellow
        throw "Build failed: $Out"
    }
}

function Quote([string]$Arg) {
    if ($Arg -match '\s') { return "`"$Arg`"" }
    return $Arg
}

#! Pushes a .prg to the running simulator. Without -Wait it runs detached, since it
#! stays attached until the simulator closes. With -Wait it returns the output lines.
function Invoke-MonkeyDo([string]$Prg, [string[]]$Extra = @(), [switch]$Wait) {
    $javaArgs = @('-Xms32m', '-Xmx160m', '-classpath', "$SdkBin\monkeybrains.jar",
        'com.garmin.monkeybrains.monkeydodeux.MonkeyDoDeux',
        '-f', $Prg, '-d', $Device, '-s', "$SdkBin\shell.exe") + $Extra
    if ($Wait) {
        & java @javaArgs | Tee-Object -Variable output | Out-Host
        return $output
    }
    Start-Process java -ArgumentList (($javaArgs | ForEach-Object { Quote $_ }) -join ' ') -WindowStyle Hidden
}

function Close-Simulator {
    $sim = Get-Process simulator -ErrorAction SilentlyContinue
    if (-not $sim) {
        return
    }
    $sim | Stop-Process -Force
    $sim | Wait-Process -Timeout 15 -ErrorAction SilentlyContinue
    Write-Host 'Simulator closed.'
}

function Open-Simulator {
    Start-Process "$SdkBin\simulator.exe"
    $deadline = (Get-Date).AddSeconds(30)
    do {
        Start-Sleep -Milliseconds 500
        $sim = Get-Process simulator -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }
    } until ($sim -or (Get-Date) -gt $deadline)
    if (-not $sim) {
        throw 'The simulator did not start.'
    }
    # The window shows a moment before the simulator accepts apps.
    Start-Sleep -Seconds 3
}

#! Builds a copy of the field in %TEMP% whose compute() fakes a live session. The repo
#! is untouched. It shares the real app's ID, so the simulator's stored sessions are
#! shared too: resetting an activity in demo mode logs a fake session there (only in
#! the simulator, never on the watch).
function Invoke-DemoBuild {
    $dir = Join-Path $env:TEMP 'PointTally-demo'
    if (Test-Path $dir) {
        Remove-Item $dir -Recurse -Force
    }
    # The field's jungle reaches the rules through ../../shared, so the copy keeps the repo's layout.
    New-Item -ItemType Directory "$dir\apps" | Out-Null
    Copy-Item apps\field -Destination "$dir\apps" -Recurse
    Copy-Item shared -Destination $dir -Recurse
    $app = "$dir\apps\field"
    New-Item -ItemType Directory -Force "$app\bin" | Out-Null

    $field = "$app\source\PointTallyField.mc"
    $anchor = '        // Scored exactly as commitSession will score it.'
    $ms = $DemoMinutes * 60000
    $fake = "        _timerMs = $ms; _elapsedMs = $ms; _avgHr = $DemoHr; _maxHr = 190;"
    if ($DemoKmh -gt 0) {
        # A Float literal needs its decimal point, whatever the PC's culture.
        $metres = ($DemoKmh * 1000 * $DemoMinutes / 60).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)
        $fake += " _distanceM = $metres; _sport = $DemoSport;"
    }
    $fake += " // DEMO: fake live session"
    $text = [IO.File]::ReadAllText($field)
    if (-not $text.Contains($anchor)) {
        throw 'Demo: the line to patch in PointTallyField.compute() has changed; update tools\sim.ps1.'
    }
    [IO.File]::WriteAllText($field, $text.Replace($anchor, "$fake`n$anchor"))

    Invoke-Compiler "$app\monkey.jungle" "$app\bin\PointTally.prg"
    return "$app\bin\PointTally.prg"
}

#! Builds a copy of the glance app (or the widget, which compiles the glance app's source) in
#! %TEMP% that seeds its Storage with a demo week when it starts. The repo is untouched. It shares
#! the real app's ID, so the simulator's stored week is replaced by the demo's (only in the
#! simulator, never on the watch).
function Invoke-GlanceDemoBuild {
    $dir = Join-Path $env:TEMP "PointTally-$Project-demo"
    if (Test-Path $dir) {
        Remove-Item $dir -Recurse -Force
    }
    Update-GeneratedShared
    # The glance's jungle reaches ../../shared/test and the field's drawables, so the copy keeps
    # the repo's layout.
    New-Item -ItemType Directory "$dir\apps\field" | Out-Null
    Copy-Item apps\glance -Destination "$dir\apps" -Recurse
    if ($IsWidget -or $IsApi) {
        Copy-Item "apps\$Project" -Destination "$dir\apps" -Recurse
    }
    Copy-Item apps\field\resources -Destination "$dir\apps\field" -Recurse
    Copy-Item shared -Destination $dir -Recurse
    $app = "$dir\apps\$Project"
    Copy-Item tools\glance_demo\GlanceDemo.mc "$app\source\"
    New-Item -ItemType Directory -Force "$app\bin" | Out-Null

    # The API build starts from the glance app's own TallyApp, and its demo adds a walk that
    # just ended, for the fetch to ask about (api-watch-spike).
    $entry = if ($IsWidget) { 'WidgetApp' } else { 'TallyApp' }
    $source = if ($IsApi) { "$dir\apps\glance\source\$entry.mc" } else { "$app\source\$entry.mc" }
    $seed = if ($IsApi) { 'GlanceDemo.seed(); GlanceDemo.seedRecent();' } else { 'GlanceDemo.seed();' }
    $anchor = '    public function onStart(state as Dictionary?) as Void {'
    $text = [IO.File]::ReadAllText($source)
    if (-not $text.Contains($anchor)) {
        throw "Demo: the line to patch in $entry.onStart() has changed; update tools\sim.ps1."
    }
    [IO.File]::WriteAllText($source, $text.Replace($anchor, "$anchor`n        $seed // DEMO: seeded week"))

    Invoke-Compiler "$app\monkey.jungle" "$app\bin\$PrgName"
    return "$app\bin\$PrgName"
}

try {
    switch ($Action) {
        'close' {
            Close-Simulator
        }
        'build' {
            Invoke-Compiler $Jungle $Prg
        }
        'screens' {
            if (-not $IsGlance) {
                throw 'Only the glance app has screens: add -Project glance.'
            }
            # The app's manifest with the tour as its entry, as tools\ci\monkeyc.sh writes it.
            $gen = Join-Path $Root 'tools\screens\gen'
            New-Item -ItemType Directory -Force $gen | Out-Null
            $manifest = [IO.File]::ReadAllText((Join-Path $ProjectDir 'manifest.xml'))
            [IO.File]::WriteAllText((Join-Path $gen 'manifest.xml'), $manifest.Replace('entry="TallyApp"', 'entry="ScreensApp"'))
            $screensPrg = Join-Path $ProjectDir "bin\screens\$DeviceDir$PrgName"
            Invoke-Compiler (Join-Path $Root 'tools\screens\screens.jungle') $screensPrg
            Close-Simulator
            $out = Join-Path $Root "tools\screens\bin\$Device"
            & py (Join-Path $Root 'tools\screens\capture.py') $screensPrg --device $Device --out $out | Out-Host
            $status = $LASTEXITCODE
            Close-Simulator
            if ($status -ne 0) {
                throw "The capture reported problems (above). Whatever it took is in $out."
            }
            Write-Host "The screens are in $out."
        }
        'test' {
            Close-Simulator
            if (-not $NoBuild) {
                Invoke-Compiler $Jungle $TestPrg @('--unit-test')
            }
            Open-Simulator
            $output = Invoke-MonkeyDo $TestPrg @('-t') -Wait
            Close-Simulator
            # monkeydo's exit code is non-zero even when every test passes, so read the last
            # line instead: PASSED or FAILED, with the counts. Check-Repo.cmd relies on this.
            $last = @($output | Where-Object { "$_".Trim() }) | Select-Object -Last 1
            if ("$last" -notlike 'PASSED*') {
                throw "Unit tests failed: $last"
            }
        }
        'open' {
            Close-Simulator
            if ($Demo -and $UsesGlanceSource) {
                $prg = Invoke-GlanceDemoBuild
            } elseif ($Demo) {
                $prg = Invoke-DemoBuild
            } else {
                if (-not $NoBuild) {
                    Invoke-Compiler $Jungle $Prg
                }
                $prg = $Prg
            }
            $extra = @()
            $settings = Join-Path (Split-Path $prg) ($PrgName -replace '\.prg$', '-settings.json')
            if (Test-Path $settings) {
                $extra = @('-a', "$settings;$SettingsDest")
            }
            Open-Simulator
            Invoke-MonkeyDo $prg $extra
            if ($Demo -and $UsesGlanceSource) {
                Write-Host "Simulator open with the DEMO week seeded into the $Project app."
            } elseif ($Demo) {
                $speed = if ($DemoKmh -gt 0) { " at $DemoKmh km/h (sport $DemoSport)" } else { '' }
                Write-Host "Simulator open with the DEMO field: $DemoHr bpm average for $DemoMinutes min$speed (max HR 190)."
            } elseif ($UsesGlanceSource) {
                Write-Host "Simulator open with the $Project app. Trigger its background service from"
                Write-Host 'Simulation > Trigger Background Event, and set the birth date from its own menu.'
            } else {
                Write-Host 'Simulator open with PointTally. Start the timer (and a FIT playback for heart rate) to see the live preview.'
            }
        }
    }
} catch {
    Write-Host "ERROR: $_" -ForegroundColor Red
    exit 1
}
# Explicit, so monkeydo's non-zero exit code doesn't leak out as a failure.
exit 0
