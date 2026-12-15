<#
.SYNOPSIS
    Sends steady requests to the Orders API for a set duration, so the alert has data.

.DESCRIPTION
    Goes round a fixed list of read requests: the catalog, each product, and price quotes over every
    currency and discount level. It places no orders: the stock would run out and answer 409.
    Every minute it prints the responses by status; at the end, the totals and the time of the
    first and last HTTP 5xx (UTC), to compare with the alert's fired and resolved times.

    The app's address is an identifier: it is never printed. Don't paste it anywhere either.

.EXAMPLE
    $app = az webapp list --resource-group <resource-group> --query '[0].defaultHostName' --output tsv
    ./scripts/Send-Traffic.ps1 -BaseUrl "https://$app" -DurationMinutes 15
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    # Address of the app, for example http://127.0.0.1:8000.
    [Parameter(Mandatory)]
    [uri]$BaseUrl,

    [ValidateRange(0.1, 240)]
    [double]$DurationMinutes = 15,

    [ValidateRange(0.1, 10)]
    [double]$RequestsPerSecond = 2,

    [ValidateRange(1, 120)]
    [int]$TimeoutSeconds = 10
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not $BaseUrl.IsAbsoluteUri -or $BaseUrl.Scheme -notin 'http', 'https') { throw 'BaseUrl must start with http:// or https://' }

$paths = @('/products')
foreach ($product in 'p-100', 'p-101', 'p-102', 'p-103', 'p-104') {
    $paths += "/products/$product"
    foreach ($quantity in 1, 10, 50) {
        foreach ($currency in 'USD', 'EUR', 'GBP', 'CAD') {
            $paths += "/prices/${product}?quantity=$quantity&currency=$currency"
        }
    }
}
# Shuffled once, the same way every run: each kind of request comes up within seconds.
$paths = $paths | Get-Random -Shuffle -SetSeed 1

function Format-Count([System.Collections.IDictionary]$Counts) {
    ($Counts.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name): $($_.Value)" }) -join ', '
}

$total = @{}
$minute = @{}
$firstError = $null
$lastError = $null
$interval = 1 / $RequestsPerSecond
$sent = 0
$nextReport = 60
$client = [System.Net.Http.HttpClient]::new()
$client.Timeout = [timespan]::FromSeconds($TimeoutSeconds)

Write-Host "Sending $RequestsPerSecond requests per second for $DurationMinutes minutes (Ctrl+C stops)."
$clock = [System.Diagnostics.Stopwatch]::StartNew()
try {
    while ($clock.Elapsed.TotalMinutes -lt $DurationMinutes) {
        $address = [uri]::new($BaseUrl, $paths[$sent % $paths.Count])
        try {
            $response = $client.GetAsync($address).GetAwaiter().GetResult()
            $status = [string][int]$response.StatusCode
            $response.Dispose()
        }
        catch {
            # No answer at all (timeout, connection refused): counted, and shown in the report.
            $status = 'no answer'
        }
        $sent++
        $total[$status] = 1 + ($total[$status] ?? 0)
        $minute[$status] = 1 + ($minute[$status] ?? 0)
        if ($status -match '^5\d\d$') {
            $lastError = [datetime]::UtcNow
            if (-not $firstError) {
                $firstError = $lastError
                Write-Host "$($firstError.ToString('HH:mm:ss')) UTC  first HTTP 5xx ($status)"
            }
        }
        if ($clock.Elapsed.TotalSeconds -ge $nextReport) {
            Write-Host "$([datetime]::UtcNow.ToString('HH:mm:ss')) UTC  $(Format-Count $minute)"
            $minute = @{}
            $nextReport += 60
        }
        $wait = $sent * $interval - $clock.Elapsed.TotalSeconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]($wait * 1000)) }
    }
}
finally {
    $client.Dispose()
    Write-Host ''
    Write-Host "Requests : $sent ($(Format-Count $total))"
    if ($firstError) {
        Write-Host "First 5xx: $($firstError.ToString('yyyy-MM-dd HH:mm:ss')) UTC"
        Write-Host "Last 5xx : $($lastError.ToString('yyyy-MM-dd HH:mm:ss')) UTC"
    }
}
if ($total.Count -eq 1 -and $total.ContainsKey('no answer')) { throw 'The app never answered: check BaseUrl' }
