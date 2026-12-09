function Test-SplitHost([string]$PeerHost) {
    $addresses = [Net.Dns]::GetHostAddresses($PeerHost)
    return [bool]($addresses | Where-Object { -not [Net.IPAddress]::IsLoopback($_) })
}

function Assert-SplitKafkaReady([string]$Bootstrap, [bool]$Split) {
    $libs = Join-Path $PSScriptRoot '../kafka-ui-portal/kafka_2.13-4.4.0/libs'
    $probe = Join-Path $PSScriptRoot 'CheckSplitKafka.java'
    $java = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin/java.exe' } else { 'java.exe' }
    $splitMode = $Split.ToString().ToLowerInvariant()
    & $java -cp (Join-Path $libs '*') $probe $Bootstrap $splitMode
    if ($LASTEXITCODE -ne 0) {
        throw "Kafka is not ready at $Bootstrap. Both launchers must use the same broker. If using the bundled portal, restart it with start-portal.cmd <KAFKA_LAN_IP>, then restart the broker."
    }
}
