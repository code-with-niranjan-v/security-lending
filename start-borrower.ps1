param(
    [ValidateRange(10, 1800)]
    [int]$StartupTimeoutSeconds = 240
)

$ArgumentList = @($args)

$ErrorActionPreference = 'Stop'
$Ip = ''
$KafkaIp = 'localhost'
$LendoraKey = $env:LENDORA_PROVISIONING_KEY

for ($i = 0; $i -lt $ArgumentList.Count; $i++) {
    if ($ArgumentList[$i] -match '^(-{1,2}|/)(ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --ip.' }
        $Ip = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(kafka-ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --kafka-ip.' }
        $KafkaIp = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(lendora-key)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --lendora-key.' }
        $LendoraKey = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(help|\?)$') {
        Write-Host 'Usage: start-borrower.cmd --ip <lender-system-ip> [--kafka-ip <kafka-ip>] [--lendora-key <shared-key>]'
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

function Start-Window([string]$Name, [string]$Folder, [string]$Command) {
    $directory = Join-Path $PSScriptRoot $Folder
    Write-Host "Starting $Name..."
    $arguments = '/d /k title "' + $Name + '" & ' + $Command
    Start-Process -FilePath $env:ComSpec -WorkingDirectory $directory -WindowStyle Normal `
        -ArgumentList $arguments
}

if (-not (Test-Port 5432)) { throw 'Start PostgreSQL on port 5432 and create the borrower databases.' }
if (-not (Test-Port 9092 $KafkaIp)) { throw "Kafka broker is not reachable at ${KafkaIp}:9092. Start Kafka or use --kafka-ip <ip>." }

if ([string]::IsNullOrWhiteSpace($Ip)) {
    Write-Host 'Warning: --ip was not supplied. Borrower-side FIX and lender HTTP calls will use localhost.'
    $Ip = 'localhost'
}

$commonKafka = '--spring.kafka.bootstrap-servers=' + $KafkaIp + ':9092'

if ([string]::IsNullOrWhiteSpace($LendoraKey)) {
    throw 'Set the same --lendora-key value used by start-lender.cmd.'
}
if ($LendoraKey.Length -lt 32) { throw 'The Lendora provisioning key must contain at least 32 characters.' }

$env:LENDORA_PROVISIONING_KEY = $LendoraKey
$env:LENDORA_ROUTING_ENABLED = 'true'
$env:LENDORA_AUTH_ENABLED = 'true'
$env:LENDORA_AUTH_URL = 'http://' + $Ip + ':8086'
$env:LENDORA_ALLOWED_ORIGINS = 'http://' + $Ip + ':5173,http://' + $Ip + ':5175,http://' + $Ip + ':5176,http://localhost:5173,http://localhost:5175,http://localhost:5176'

Start-Window 'Borrower market data' 'market-data-service' 'call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --spring.jpa.hibernate.ddl-auto=update"'
Start-Window 'Borrower FIX adapter' 'fix-adapter-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.profiles=borrower -Dspring-boot.run.arguments="--server.address=0.0.0.0 ' + $commonKafka + ' --adapter.routes[0].counterparty-id=LENDER_DEMO --adapter.routes[0].target-comp-id=LENDER_DEMO --adapter.routes[0].organization-ids=1 --adapter.routes[0].host=' + $Ip + ' --adapter.routes[0].port=9876 --adapter.lendora-url=http://' + $Ip + ':8086 --adapter.lendora-routing-enabled=true --adapter.lendora-key=' + $LendoraKey + '"')
Start-Window 'Borrower service' 'borrower-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --lendora.auth-enabled=true --lendora.auth-url=http://' + $Ip + ':8086 --lendora.provisioning-key=' + $LendoraKey + ' --lendora.allowed-origins=http://' + $Ip + ':5173,http://' + $Ip + ':5175,http://' + $Ip + ':5176,http://localhost:5173,http://localhost:5175,http://localhost:5176 --borrower.frontend-origin=http://' + $Ip + ':5173 ' + $commonKafka + ' --borrower.market-data-url=http://127.0.0.1:8080 --recovery.lender-adapter-url=http://' + $Ip + ':8083 --recovery.lender-service-url=http://' + $Ip + ':8084"')

Wait-Ready 'Borrower market data' { (Get-Json 8080 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Borrower service' { (Get-Json 8081 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Borrower FIX adapter' { (Get-Json 8082 '/api/v1/adapter/status').success -eq $true }

Write-Host ''
Write-Host "Borrower side started. Counterparty lender IP: $Ip"
Write-Host "FIX target: ${Ip}:9876"
Write-Host "Kafka: ${KafkaIp}:9092"
