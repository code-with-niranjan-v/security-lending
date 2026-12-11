param(
    [ValidateRange(10, 1800)]
    [int]$StartupTimeoutSeconds = 240
)

$ArgumentList = @($args)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/SplitKafka.ps1')
$Ip = ''
$Version2Borrower = $false
$LenderIp = 'localhost'
$KafkaIp = ''
$LendoraKey = $env:LENDORA_PROVISIONING_KEY

for ($i = 0; $i -lt $ArgumentList.Count; $i++) {
    if ($ArgumentList[$i] -match '^(-{1,2}|/)(ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --ip.' }
        $Ip = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(lender-ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --lender-ip.' }
        $LenderIp = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(kafka-ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --kafka-ip.' }
        $KafkaIp = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(lendora-key)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --lendora-key.' }
        $LendoraKey = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(version2-borrower)$') {
        $Version2Borrower = $true
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(help|\?)$') {
        Write-Host 'Usage: start-lender.cmd --ip <borrower-system-ip> [--lender-ip <lender-public-ip>] [--kafka-ip <kafka-ip>] [--lendora-key <shared-key>] [--version2-borrower]'
        exit 0
    }
}

function Test-Port([int]$Port, [string]$Address = '127.0.0.1') {
    $client = $null
    try {
        $ipAddress = $null
        try {
            $ipAddress = [Net.IPAddress]::Parse($Address)
        } catch {
            $resolved = [Net.Dns]::GetHostAddresses($Address) | Where-Object {
                $_.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork
            } | Select-Object -First 1
            if ($null -eq $resolved) { return $false }
            $ipAddress = $resolved
        }
        $client = [Net.Sockets.TcpClient]::new($ipAddress.AddressFamily)
        return $client.ConnectAsync($ipAddress, $Port).Wait(500) -and $client.Connected
    } catch { return $false } finally { if ($null -ne $client) { $client.Dispose() } }
}

function Get-Json([int]$Port, [string]$Path) {
    try { Invoke-RestMethod -Uri "http://127.0.0.1:$Port$Path" -TimeoutSec 4 } catch { $null }
}

function Wait-Ready([string]$Name, [scriptblock]$Check) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        if (& $Check) { return }
        Start-Sleep -Seconds 2
    } while ($timer.Elapsed.TotalSeconds -lt $StartupTimeoutSeconds)
    throw "$Name did not become ready within $StartupTimeoutSeconds seconds."
}

function Get-LocalIPv4 {
    $addresses = [Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object {
        $_.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork -and
        $_.IPAddressToString -ne '127.0.0.1'
    }
    $address = $addresses | Select-Object -First 1
    if ($null -eq $address) { return '127.0.0.1' }
    return $address.IPAddressToString
}

function Start-Window([string]$Name, [string]$Folder, [string]$Command) {
    $directory = Join-Path $PSScriptRoot $Folder
    Write-Host "Starting $Name..."
    $arguments = '/d /k title "' + $Name + '" & ' + $Command
    Start-Process -FilePath $env:ComSpec -WorkingDirectory $directory -WindowStyle Normal `
        -ArgumentList $arguments
}

if (-not (Test-Port 5432)) { throw 'Start PostgreSQL on port 5432 and create the lender databases.' }

if ([string]::IsNullOrWhiteSpace($Ip)) {
    Write-Host 'Warning: --ip was not supplied. Lender-side borrower HTTP calls will use localhost.'
    $Ip = 'localhost'
}

if ([string]::IsNullOrWhiteSpace($KafkaIp)) {
    $KafkaIp = if ($Version2Borrower) { 'localhost' } else { $LenderIp }
}
$kafkaBootstrap = "${KafkaIp}:9092"
Assert-SplitKafkaReady $kafkaBootstrap (-not $Version2Borrower -and (Test-SplitHost $Ip))
$commonKafka = "--spring.kafka.bootstrap-servers=$kafkaBootstrap"

if ([string]::IsNullOrWhiteSpace($LendoraKey)) {
    $keyDirectory = Join-Path $PSScriptRoot 'runtime'
    $keyPath = Join-Path $keyDirectory 'lendora-provisioning.key'
    if (-not (Test-Path -LiteralPath $keyPath)) {
        $null = New-Item -ItemType Directory -Path $keyDirectory -Force
        $bytes = New-Object byte[] 32
        $random = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $random.GetBytes($bytes) } finally { $random.Dispose() }
        $LendoraKey = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
        [IO.File]::WriteAllText($keyPath, $LendoraKey)
    } else {
        $LendoraKey = [IO.File]::ReadAllText($keyPath).Trim()
    }
}
if ($LendoraKey.Length -lt 32) { throw 'The Lendora provisioning key must contain at least 32 characters.' }

$env:LENDORA_PROVISIONING_KEY = $LendoraKey
$env:LENDORA_ROUTING_ENABLED = 'true'
$env:LENDORA_AUTH_ENABLED = 'true'
$env:LENDORA_AUTH_URL = 'http://localhost:8086'
$env:LENDORA_LENDER_SERVICE_URL = 'http://localhost:8084'
$env:LENDORA_BORROWER_SERVICE_URL = 'http://' + $Ip + ':8081'
$env:LENDORA_ALLOWED_ORIGINS = '*'

$env:BORROWER_SERVICE_URL = 'http://' + $Ip + ':8081'
$env:LENDER_SERVICE_URL = 'http://127.0.0.1:8084'
$env:LIFECYCLE_SERVICE_URL = 'http://127.0.0.1:8085'
$env:MARKET_DATA_SERVICE_URL = 'http://127.0.0.1:8080'
$env:LENDORA_SERVICE_URL = 'http://127.0.0.1:8086'
$env:BORROWER_FIX_ADAPTER_URL = 'http://' + $Ip + ':8082'
$env:LENDER_FIX_ADAPTER_URL = 'http://127.0.0.1:8083'
$env:GATEWAY_FRONTEND_ORIGIN_1 = '*'
$env:GATEWAY_FRONTEND_ORIGIN_2 = '*'
$env:GATEWAY_FRONTEND_ORIGIN_3 = '*'
$env:GATEWAY_FRONTEND_ORIGIN_4 = '*'

$fixPeer = ' --adapter.routes[0].counterparty-id=BORROWER_DEMO --adapter.routes[0].target-comp-id=BORROWER_DEMO --adapter.routes[0].organization-ids=1'
if ($Version2Borrower) {
    $defaults = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'config/version2-lender.example.psd1')
    $counterparty = if ($env:VERSION2_FIX_COUNTERPARTY_ID) { $env:VERSION2_FIX_COUNTERPARTY_ID } else { $defaults.BorrowerConnectionExternalId }
    $compId = if ($env:VERSION2_FIX_COMP_ID) { $env:VERSION2_FIX_COMP_ID } else { $defaults.BorrowerFixCompId }
    $organizationId = if ($env:VERSION2_FIX_ORGANIZATION_ID) { $env:VERSION2_FIX_ORGANIZATION_ID } else { $defaults.BorrowerOrganizationId }
    if ($counterparty -notmatch '^[A-Za-z0-9_.:-]+$' -or $compId -notmatch '^[A-Za-z0-9_.-]{1,64}$' -or $organizationId -notmatch '^[1-9][0-9]*$') {
        throw 'Set VERSION2_FIX_COUNTERPARTY_ID, VERSION2_FIX_COMP_ID and VERSION2_FIX_ORGANIZATION_ID for the registered borrower connection.'
    }
    $fixPeer = " --adapter.routes[0].counterparty-id=$counterparty --adapter.routes[0].target-comp-id=$compId --adapter.routes[0].organization-ids=$organizationId"
}

Start-Window 'Lender market data' 'market-data-service' 'call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --spring.jpa.hibernate.ddl-auto=update"'
Start-Window 'Lender FIX adapter' 'fix-adapter-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.profiles=lender -Dspring-boot.run.arguments="--server.address=0.0.0.0 ' + $commonKafka + ' --adapter.listen-address=0.0.0.0 --adapter.listen-port=9876' + $fixPeer + ' --adapter.lendora-url=http://localhost:8086 --adapter.lendora-routing-enabled=true --adapter.lendora-key=' + $LendoraKey + '"')
$version2Options = if ($Version2Borrower) {
    " --lender.version2-loan-approval-events=true --lender.version2-mapping.enabled=true --lender.version2-mapping.borrower-host=$Ip --lender.version2-mapping.counterparty=$counterparty --lender.version2-mapping.borrower-fix-comp-id=$compId --lender.version2-mapping.organization-id=$organizationId --server.forward-headers-strategy=none"
} else { '' }
Start-Window 'Lender service' 'lender-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --lender.kafka-enabled=true --lender.outbox-poll-ms=1000 --lendora.auth-enabled=true --lendora.auth-url=http://localhost:8086 --lendora.provisioning-key=' + $LendoraKey + ' ' + $commonKafka + ' --lender.market-data-url=http://127.0.0.1:8080 --recovery.borrower-adapter-url=http://' + $Ip + ':8082 --lender.lifecycle-url=http://127.0.0.1:8085 --lendora.borrower-institution-id=BORROWER_DEMO' + $version2Options + '"')
Start-Window 'Lendora account service' 'lendora-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --lendora.provisioning-key=' + $LendoraKey + ' --lendora.lender-url=http://127.0.0.1:8084 --lendora.borrower-url=http://' + $Ip + ':8081"')
Start-Window 'Lendora account UI' 'lendora' ('set "VITE_AUTH_API_URL=http://' + $LenderIp + ':8086/api/v1"& set "VITE_LENDDESK_URL=http://' + $LenderIp + ':5175"& set "VITE_BORROWDESK_URL=http://' + $LenderIp + ':5173"& set "LENDORA_PROXY_TARGET=http://127.0.0.1:8086"& call npm run dev -- --host 0.0.0.0 --port 5176 --strictPort')
if (-not $Version2Borrower) { Start-Window 'BorrowDesk' 'borrowdesk' ('set "VITE_API_BASE_URL=http://' + $LenderIp + ':8090"& set "VITE_LENDORA_API_URL=http://' + $LenderIp + ':8090/api/v1"& set "VITE_LENDORA_URL=http://' + $LenderIp + ':5176"& set "VITE_LENDDESK_URL=http://' + $LenderIp + ':5175"& set "VITE_MARKET_DATA_API=http://' + $LenderIp + ':8090/market-data"& call npm run dev -- --host 0.0.0.0 --port 5173 --strictPort') }
Start-Window 'LendDesk' 'lenddesk' ('set "VITE_LENDER_API_URL=http://' + $LenderIp + ':8090/lender"& set "VITE_LENDORA_API_URL=http://' + $LenderIp + ':8090/api/v1"& set "VITE_LENDORA_URL=http://' + $LenderIp + ':5176"& set "VITE_BORROWDESK_URL=http://' + $LenderIp + ':5173"& call npm run dev -- --host 0.0.0.0 --port 5175 --strictPort')
Start-Window 'Lifecycle service' 'lifecycle-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 ' + $commonKafka + ' --lifecycle.market-data-url=http://127.0.0.1:8080"')
Start-Window 'API Gateway' 'api-gateway' 'call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0"'

Wait-Ready 'Lender market data' { (Get-Json 8080 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Lender FIX adapter' { (Get-Json 8083 '/api/v1/adapter/status').success -eq $true }
Wait-Ready 'Lender service' { (Get-Json 8084 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Lendora account service' { (Get-Json 8086 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Lifecycle service' { (Get-Json 8085 '/actuator/health').status -eq 'UP' }
Wait-Ready 'LendDesk' { try { (Invoke-WebRequest -Uri 'http://127.0.0.1:5175/' -TimeoutSec 4).StatusCode -eq 200 } catch { $false } }
Wait-Ready 'Lendora account UI' { try { (Invoke-WebRequest -Uri 'http://127.0.0.1:5176/' -TimeoutSec 4).StatusCode -eq 200 } catch { $false } }
Wait-Ready 'API Gateway' { (Get-Json 8090 '/actuator/health').status -eq 'UP' }

Write-Host ''
if ($LenderIp -eq 'localhost') {
    Write-Host 'Lendora account service: http://localhost:8086'
    Write-Host 'Lendora account UI:      http://localhost:5176'
} else {
    Write-Host "Lendora account service: http://${LenderIp}:8086"
    Write-Host "Lendora account UI:      http://${LenderIp}:5176"
}
if (-not $Version2Borrower) { Write-Host "BorrowDesk:              http://${LenderIp}:5173" }
Write-Host "LendDesk:                http://${LenderIp}:5175"
Write-Host "Lender side started. Counterparty borrower IP: $Ip"
Write-Host 'FIX listener: 0.0.0.0:9876'
Write-Host "Kafka: ${KafkaIp}:9092"
Write-Host "API Gateway:             http://${LenderIp}:8090"
