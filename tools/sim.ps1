<#
.SYNOPSIS
    Opens or closes the Connect IQ simulator with PointTally loaded, or runs the tests.

.DESCRIPTION
    open   Builds the field, restarts the simulator and loads the field with its settings.
           -Demo loads a copy (built in %TEMP%) that fakes a live session, so the
           in-activity preview shows without starting an activity or a FIT playback.
    close  Closes the simulator.
    test   Builds the unit tests, runs them in the simulator, then closes it.
    build  Only builds bin\PointTally.prg (used by deploy_watch.ps1). The simulator is left alone.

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
#>
param(
    [ValidateSet('open', 'close', 'test', 'build')]
    [string]$Action = 'open',
    [switch]$Demo,
    # The demo's average HR and elapsed time. Max HR is fixed at 190 (age 30).
    [int]$DemoHr = 128,
    [int]$DemoMinutes = 35,
    # The demo's average speed in km/h (0 = no distance, so no speed workout), and its sport
    # as an Activity.SPORT_* value: 1 run, 2 cycling, 5 swimming.
    [double]$DemoKmh = 0,
    [int]$DemoSport = 1,
    # Load what's already in bin\ instead of building.
    [switch]$NoBuild
)

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$Sdk = (Get-Content "$env:APPDATA\Garmin\ConnectIQ\current-sdk.cfg" -Raw).Trim()
$SdkBin = Join-Path $Sdk 'bin'
$Key = Join-Path $HOME '.garmin\developer_key.der'
$Device = 'vivoactive5'
# Keep the file name PointTally.prg everywhere: the simulator remembers an app by the
# first file name it saw (see CLAUDE.md).
$SettingsDest = 'GARMIN\Settings\POINTTALLY-settings.json'
# Small-footprint JVM: serial GC and the quick JIT only. If Java still runs out of
# memory, its crash files go to %TEMP% rather than the repo root.
$JvmLean = @('-XX:+UseSerialGC', '-XX:TieredStopAtLevel=1',
    "-XX:ErrorFile=$env:TEMP\pointtally_hs_err_%p.log", "-XX:ReplayDataFile=$env:TEMP\pointtally_replay_%p.log")

function Invoke-Compiler([string]$Jungle, [string]$Out, [string[]]$Extra = @()) {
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
    New-Item -ItemType Directory "$dir\bin" | Out-Null
    Copy-Item manifest.xml, monkey.jungle, resources, source, test -Destination $dir -Recurse

    $field = "$dir\source\PointTallyField.mc"
    $anchor = '        if (Time.now().value() >= _dayEndEpoch) {'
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

    Invoke-Compiler "$dir\monkey.jungle" "$dir\bin\PointTally.prg"
    return "$dir\bin\PointTally.prg"
}

try {
    switch ($Action) {
        'close' {
            Close-Simulator
        }
        'build' {
            Invoke-Compiler 'monkey.jungle' 'bin\PointTally.prg'
        }
        'test' {
            Close-Simulator
            if (-not $NoBuild) {
                Invoke-Compiler 'monkey.jungle' 'bin\test\PointTally.prg' @('--unit-test')
            }
            Open-Simulator
            $output = Invoke-MonkeyDo 'bin\test\PointTally.prg' @('-t') -Wait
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
            if ($Demo) {
                $prg = Invoke-DemoBuild
            } else {
                if (-not $NoBuild) {
                    Invoke-Compiler 'monkey.jungle' 'bin\PointTally.prg'
                }
                $prg = 'bin\PointTally.prg'
            }
            $extra = @()
            $settings = Join-Path (Split-Path $prg) 'PointTally-settings.json'
            if (Test-Path $settings) {
                $extra = @('-a', "$settings;$SettingsDest")
            }
            Open-Simulator
            Invoke-MonkeyDo $prg $extra
            if ($Demo) {
                $speed = if ($DemoKmh -gt 0) { " at $DemoKmh km/h (sport $DemoSport)" } else { '' }
                Write-Host "Simulator open with the DEMO field: $DemoHr bpm average for $DemoMinutes min$speed (max HR 190)."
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
