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
        Write-Host 'Usage: start-borrower.cmd --ip <lender-system-ip> [--kafka-ip <kafka-ip>]'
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

if (-not (Test-Port 5432)) { throw 'Start PostgreSQL on port 5432 and create the borrower databases.' }
if (-not (Test-Port 9092 $KafkaIp)) { throw "Kafka broker is not reachable at ${KafkaIp}:9092. Start Kafka or use --kafka-ip <ip>." }

if ([string]::IsNullOrWhiteSpace($Ip)) {
    Write-Host 'Warning: --ip was not supplied. Borrower-side FIX and lender HTTP calls will use localhost.'
    $Ip = 'localhost'
}

$commonKafka = '--spring.kafka.bootstrap-servers=' + $KafkaIp + ':9092'

Start-Window 'Borrower market data' 'market-data-service' 'call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --spring.jpa.hibernate.ddl-auto=update"'
Start-Window 'Borrower FIX adapter' 'fix-adapter-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.profiles=borrower -Dspring-boot.run.arguments="--server.address=0.0.0.0 ' + $commonKafka + ' --adapter.routes[0].host=' + $Ip + ' --adapter.routes[0].port=9876"')
Start-Window 'Borrower service' 'borrower-service' ('call mvnw.cmd spring-boot:run -Dspring-boot.run.arguments="--server.address=0.0.0.0 --lendora.auth-enabled=false ' + $commonKafka + ' --borrower.market-data-url=http://' + '127.0.0.1:8080 --recovery.lender-adapter-url=http://' + $Ip + ':8083 --recovery.lender-service-url=http://' + $Ip + ':8084"')
Start-Window 'BorrowDesk' 'borrowdesk' 'call npm run dev -- --host 0.0.0.0 --port 5173 --strictPort'

Wait-Ready 'Borrower market data' { (Get-Json 8080 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Borrower service' { (Get-Json 8081 '/actuator/health').status -eq 'UP' }
Wait-Ready 'Borrower FIX adapter' { (Get-Json 8082 '/api/v1/adapter/status').success -eq $true }
Wait-Ready 'BorrowDesk' { try { (Invoke-WebRequest -Uri 'http://127.0.0.1:5173/' -TimeoutSec 4).StatusCode -eq 200 } catch { $false } }

Write-Host ''
Write-Host "Borrower side started. Counterparty lender IP: $Ip"
Write-Host 'BorrowDesk: http://localhost:5173'
Write-Host "FIX target: ${Ip}:9876"
Write-Host "Kafka: ${KafkaIp}:9092"
