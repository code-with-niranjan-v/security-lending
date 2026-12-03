# Start borrower and lender systems separately

Run the matching script on each Windows system. The scripts start the side-specific databases' Java services and frontends, expose HTTP and FIX listeners on `0.0.0.0`, and configure the remote counterparty endpoints from `--ip`.

## Shared infrastructure

- Start PostgreSQL on port `5432` on both systems. Create the databases for the services running on that system.
- Start one shared Kafka broker and expose it on port `9092`.
- Open Windows Firewall ports `8080`-`8085`, `9876`, and Kafka `9092` as needed.
- The lender FIX adapter listens for the borrower session on `9876`; the borrower FIX adapter connects to the lender IP.

## Borrower system

```cmd
start-borrower.cmd --ip <LENDER_SYSTEM_IP> --kafka-ip <KAFKA_SYSTEM_IP>
```

Starts:
- Market data on `8080`
- Borrower FIX adapter on `8082`
- Borrower service on `8081`
- BorrowDesk on `5173`

## Lender system

```cmd
start-lender.cmd --ip <BORROWER_SYSTEM_IP> --kafka-ip <KAFKA_SYSTEM_IP>
```

Starts:
- Market data on `8080`
- Lender FIX adapter on `8083`
- Lender service on `8084`
- Lifecycle service on `8085`
- LendDesk on `5175`

`--kafka-ip` is optional and defaults to `localhost`. If Kafka and the services all run on one of the two machines, set `--kafka-ip` to that machine's IP from the other machine.

Both scripts use the demo setting `lendora.auth-enabled=false`. Use `start-lendora.cmd` for authenticated Lendora operation.
