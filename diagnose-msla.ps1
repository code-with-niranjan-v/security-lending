param(
    [Parameter(Mandatory=$true)][string]$LenderIp,
    [Parameter(Mandatory=$true)][string]$BorrowerIp
)

function Show-Result([string]$Name, [string]$Url) {
    Write-Host "`n=== $Name ==="
    try {
        $result = Invoke-RestMethod -Uri $Url -TimeoutSec 5
        $result | ConvertTo-Json -Depth 8
    } catch {
        Write-Host "ERROR: $($_.Exception.Message)"
    }
}

Show-Result 'Lender FIX status' "http://${LenderIp}:8083/api/v1/adapter/status"
Show-Result 'Lender FIX outbound queue' "http://${LenderIp}:8083/api/v1/adapter/outbound?page=0&size=20"
Show-Result 'Lender FIX failures' "http://${LenderIp}:8083/api/v1/adapter/failures?page=0&size=20"
Show-Result 'Borrower FIX status' "http://${BorrowerIp}:8082/api/v1/adapter/status"
Show-Result 'Borrower FIX inbound queue' "http://${BorrowerIp}:8082/api/v1/adapter/inbound?page=0&size=20"
Show-Result 'Borrower FIX publications' "http://${BorrowerIp}:8082/api/v1/adapter/publications?page=0&size=20"
Show-Result 'Borrower FIX failures' "http://${BorrowerIp}:8082/api/v1/adapter/failures?page=0&size=20"
