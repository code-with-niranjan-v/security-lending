param([ValidateRange(10, 1800)][int]$StartupTimeoutSeconds = 240)

$ErrorActionPreference = 'Stop'

$examplePath = Join-Path $PSScriptRoot 'config/version2-lender.example.psd1'
$configPath = Join-Path $PSScriptRoot 'config/version2-lender.psd1'
if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    Copy-Item -LiteralPath $examplePath -Destination $configPath
    throw "Created $configPath. Fill in BorrowerHost and LenderHost once, then rerun start-version2-lender.cmd."
}

$defaults = Import-PowerShellDataFile -LiteralPath $examplePath
$config = Import-PowerShellDataFile -LiteralPath $configPath
foreach ($name in 'BorrowerConnectionExternalId', 'BorrowerOrganizationId', 'BorrowerFixCompId', 'KafkaHost') {
    if ([string]::IsNullOrWhiteSpace($config[$name])) {
        $config[$name] = $defaults[$name]
    }
}
foreach ($name in 'BorrowerHost', 'LenderHost', 'KafkaHost') {
    if ($config[$name] -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]*$') {
        throw "Set $name to an IPv4 address or hostname in $configPath."
    }
}
if ($config.BorrowerConnectionExternalId -notmatch '^[A-Za-z0-9_.:-]+$' -or
    $config.BorrowerOrganizationId -notmatch '^[1-9][0-9]*$' -or
    $config.BorrowerFixCompId -notmatch '^[A-Za-z0-9_.-]{1,64}$') {
    throw "Set BorrowerConnectionExternalId, BorrowerOrganizationId and BorrowerFixCompId in $configPath."
}

$env:VERSION2_FIX_COUNTERPARTY_ID = $config.BorrowerConnectionExternalId
$env:VERSION2_FIX_ORGANIZATION_ID = $config.BorrowerOrganizationId
$env:VERSION2_FIX_COMP_ID = $config.BorrowerFixCompId

$launcherArguments = @('--version2-borrower', '--ip', $config.BorrowerHost,
    '--lender-ip', $config.LenderHost, '--kafka-ip', $config.KafkaHost)
& (Join-Path $PSScriptRoot 'start-lender.ps1') -StartupTimeoutSeconds $StartupTimeoutSeconds @launcherArguments
