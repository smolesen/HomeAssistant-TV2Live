<#
.SYNOPSIS
    One-time setup: approve an app-link domain for an app on a Google TV device,
    so Home Assistant's Android TV Remote integration can open the app with
    remote.turn_on + activity: <link>.

.DESCRIPTION
    Prerequisites on the TV (on Wi-Fi):
      Settings -> System -> Developer options -> USB debugging ON and Wireless debugging ON.

    The script:
      1. optionally pairs with the TV (-PairAddress; adb asks for the 6-digit code),
      2. connects to it (-Device),
      3. with -ListLinks: prints the web links the app declares and stops,
      4. otherwise approves -Domain for -Package and checks that -Link now opens the app.

    Turn debugging off on the TV again afterwards; the approval is kept.

.EXAMPLE
    # First time: pair (IP:port from "Pair device with pairing code") and approve TV 2 Play
    .\Approve-GoogleTvAppLink.ps1 -PairAddress 192.168.1.50:37123 -Device 192.168.1.50:41234

.EXAMPLE
    # Find the links another app declares
    .\Approve-GoogleTvAppLink.ps1 -Device 192.168.1.50:41234 -Package com.example.tvapp -ListLinks

.EXAMPLE
    # Approve another app
    .\Approve-GoogleTvAppLink.ps1 -Device 192.168.1.50:41234 -Package com.example.tvapp -Domain example.com -Link https://example.com/home
#>
[CmdletBinding()]
param(
    # IP:port shown under "IP address and port" on the Wireless debugging screen.
    [Parameter(Mandatory)]
    [string]$Device,

    # IP:port shown in the "Pair device with pairing code" dialog. Only needed the first time.
    [string]$PairAddress,

    # Package name of the Google TV app (not the phone app).
    [string]$Package = 'dk.tv2.tv2playtv',

    # Domain (Authority) from the app's http/https VIEW filter.
    [string]$Domain = 'tv2play.dk',

    # Full link to test; must match the app's filter (scheme, domain and path).
    [string]$Link = 'http://tv2play.dk/start',

    # Path to adb.exe if it is not on PATH.
    [string]$Adb = 'adb',

    # Only list the web links the app declares.
    [switch]$ListLinks
)

# Simple function (no param block) so arguments such as '-s' pass straight through to adb.
function Invoke-Adb {
    $output = & $Adb @args
    if ($LASTEXITCODE -ne 0) { throw "adb $($args -join ' ') failed:`n$($output -join "`n")" }
    $output
}

function Invoke-TvShell([string]$Command) {
    Invoke-Adb -s $Device shell $Command
}

if (-not (Get-Command $Adb -ErrorAction SilentlyContinue)) {
    throw "adb not found. Install Android platform-tools (https://developer.android.com/tools/releases/platform-tools) or pass -Adb <path to adb.exe>."
}

if ($PairAddress) {
    Write-Host "Pairing with $PairAddress - enter the 6-digit code shown on the TV." -ForegroundColor Cyan
    & $Adb pair $PairAddress
    if ($LASTEXITCODE -ne 0) { throw 'Pairing failed.' }
}

Write-Host "Connecting to $Device ..." -ForegroundColor Cyan
$connect = Invoke-Adb connect $Device
Write-Host ($connect -join "`n")
$state = (& $Adb -s $Device get-state 2>$null)
if ($state -ne 'device') {
    throw "The TV is not connected (state: '$state'). Check that Wireless debugging is on, the TV is on Wi-Fi, and accept the prompt on the TV if one appears."
}

$installed = Invoke-TvShell "pm list packages $Package" | Where-Object { $_ -eq "package:$Package" }
if (-not $installed) {
    throw "Package '$Package' is not installed. Installed packages that look similar:`n$((Invoke-TvShell 'pm list packages') -join "`n")"
}

if ($ListLinks) {
    Write-Host "`nWeb links declared by ${Package}:" -ForegroundColor Cyan
    Invoke-TvShell "dumpsys package $Package | sed -n '/Activity Resolver Table/,/Receiver Resolver Table/p'"
    Write-Host "`nLook for Action VIEW + Scheme http/https + Authority (domain) + Path; then rerun with -Domain and -Link." -ForegroundColor Yellow
    return
}

Write-Host "`nBefore:" -ForegroundColor Cyan
Invoke-TvShell "pm get-app-links --user 0 $Package"

Write-Host "`nApproving $Domain for $Package ..." -ForegroundColor Cyan
Invoke-TvShell "pm set-app-links-user-selection --user 0 --package $Package true $Domain" | Out-Null

Write-Host "`nAfter:" -ForegroundColor Cyan
$after = Invoke-TvShell "pm get-app-links --user 0 $Package"
$after

# Is the domain listed under "Enabled:" in the selection state?
$section = ''
$approved = $false
foreach ($line in $after) {
    $text = $line.Trim()
    if ($text -match ':$') { $section = $text; continue }
    if ($section -eq 'Enabled:' -and $text -eq $Domain) { $approved = $true }
}

$intent = "-a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d '$Link'"
$resolved = Invoke-TvShell "cmd package resolve-activity --brief $intent"
$handlers = Invoke-TvShell "cmd package query-activities --brief $intent"
$pkg = [regex]::Escape($Package)
$handlesLink = [bool]($handlers | Where-Object { $_ -match "^\s*$pkg/" })
$done = "Test it in Home Assistant with remote.turn_on (activity: $Link), then turn off USB and Wireless debugging on the TV."

if ($resolved | Where-Object { $_ -match "^\s*$pkg/" }) {
    Write-Host "`nOK: $Link now opens $Package." -ForegroundColor Green
    Write-Host $done -ForegroundColor Green
} elseif ($approved -and $handlesLink) {
    # A web browser installed on the TV also handles http/https links. The
    # command-line check then shows Android's chooser, but a link sent from
    # Home Assistant opens the approved app directly.
    Write-Host "`nOK: $Domain is approved for $Package, and $Link matches the app." -ForegroundColor Green
    Write-Host "A web browser on this TV also handles web links, so this check cannot confirm which app opens; the approved app should." -ForegroundColor Yellow
    Write-Host $done -ForegroundColor Green
} else {
    if (-not $approved) { Write-Warning "$Domain is not approved for $Package." }
    if (-not $handlesLink) { Write-Warning "$Package does not handle $Link." }
    Write-Warning "Check that -Domain and -Link match the app's filter (run with -ListLinks). Apps that can open the link:"
    $handlers
    exit 1
}
