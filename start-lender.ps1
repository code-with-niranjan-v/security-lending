param(
    [ValidateRange(10, 1800)]
    [int]$StartupTimeoutSeconds = 240
)

$ArgumentList = @($args)

$ErrorActionPreference = 'Stop'
$Ip = ''
$KafkaIp = 'localhost'

for ($i = 0; $i -lt $ArgumentList.Count; $i++) {
    if ($ArgumentList[$i] -match '^(-{1,2}|/)(ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --ip.' }
        $Ip = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(kafka-ip)$') {
        if ($i + 1 -ge $ArgumentList.Count) { throw 'Missing value for --kafka-ip.' }
        $KafkaIp = $ArgumentList[$i + 1]; $i++
    } elseif ($ArgumentList[$i] -match '^(-{1,2}|/)(help|\?)$') {
        Write-Host 'Usage: start-lender.cmd --ip <borrower-system-ip> [--kafka-ip <kafka-ip>]'
        exit 0
    }
}

function Test-Port([int]$Port, [string]$Address = '127.0.0.1') {
    $client = $null
    try {
        $ipAddress = [Net.IPAddress]::Parse($Address)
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
    Start-Process -FilePath $env:ComSpec -WorkingDirectory $directory -WindowStyle Normal `
        -ArgumentList '/d /k title ' + $Name + ' & ' + $Command
}

if (-not (Test-Port 5432)) { throw 'Start PostgreSQL on port 5432 and create the lender databases.' }
if (-not (Test-Port 9092 $KafkaIp)) { throw "Kafka broker is not reachable at ${KafkaIp}:9092. Start Kafka or use --kafka-ip <ip>." }

if ([string]::IsNullOrWhiteSpace($Ip)) {
    Write-Host 'Warning: --ip was not supplied. Lender-side borrower HTTP calls will use localhost.'
    $Ip = 'localhost'
}

$commonKafka = '--spring.kafka.bootstrap-servers=' + $KafkaIp + ':9092'

Start-Window 'Lender market data' 'market-data-service' 'call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --spring.jpa.hibernate.ddl-auto=update"'
Start-Window 'Lender FIX adapter' 'fix-adapter-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.profiles=lender -Dspring-boot.run.arguments="--server.address=0.0.0.0 ' + $commonKafka + ' --adapter.listen-address=0.0.0.0 --adapter.listen-port=9876"')
Start-Window 'Lender service' 'lender-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --lendora.auth-enabled=false ' + $commonKafka + ' --lender.market-data-url=http://127.0.0.1:8080 --recovery.borrower-adapter-url=http://' + $Ip + ':8082 --lender.lifecycle-url=http://127.0.0.1:8085"')
Start-Window 'Lifecycle service' 'lifecycle-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 ' + $commonKafka + ' --lifecycle.market-data-url=http://127.0.0.1:8080"')
Start-Window 'LendDesk' 'lenddesk' 'call npm run dev -- --host 0.0.0.0 --port 5175 --strictPort'

Wait-Ready 'Lender market data' { (Get-Json 8080 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Lender FIX adapter' { (Get-Json 8083 '/api/v1/adapter/status').success -eq $true }
Wait-Ready 'Lender service' { (Get-Json 8084 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Lifecycle service' { (Get-Json 8085 '/actuator/health').status -eq 'UP' }
Wait-Ready 'LendDesk' { try { (Invoke-WebRequest -Uri 'http://127.0.0.1:5175/' -TimeoutSec 4).StatusCode -eq 200 } catch { $false } }

Write-Host ''
Write-Host "Lender side started. Counterparty borrower IP: $Ip"
Write-Host 'LendDesk: http://localhost:5175'
Write-Host 'FIX listener: 0.0.0.0:9876'
Write-Host "Kafka: ${KafkaIp}:9092"
