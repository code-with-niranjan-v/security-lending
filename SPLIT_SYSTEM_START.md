# Start borrower and lender systems separately

The lender system hosts the centralized Lendora account service, Lendora UI, BorrowDesk and LendDesk. The borrower system starts only borrower backend components and reaches the lender-hosted account service through `--ip`.

## Shared infrastructure

- Start PostgreSQL on port `5432` on both systems.
- Create `lendora_db` and all lender databases on the lender system.
- Create all borrower databases on the borrower system.
- Start one shared Kafka broker and expose it on port `9092`.
- Open Windows Firewall ports `8080`-`8086`, `5173`-`5176`, `9876`, and Kafka `9092`.

## Lender system

Run the lender launcher first. It generates and stores a shared provisioning key and hosts the account service:

```cmd
start-lender.cmd --ip <BORROWER_SYSTEM_IP> --lender-ip <LENDER_SYSTEM_IP> --kafka-ip <KAFKA_SYSTEM_IP>
```

The lender launcher prints/uses the generated key. Copy the same key into the borrower command:

```cmd
start-borrower.cmd --ip <LENDER_SYSTEM_IP> --kafka-ip <KAFKA_SYSTEM_IP> --lendora-key <SHARED_KEY>
```

Lender-system URLs:
- Lendora: `http://<LENDER_SYSTEM_IP>:5176`
- BorrowDesk: `http://<LENDER_SYSTEM_IP>:5173`
- LendDesk: `http://<LENDER_SYSTEM_IP>:5175`
- API Gateway: `http://<LENDER_SYSTEM_IP>:8090`
- Lendora account API: `http://<LENDER_SYSTEM_IP>:8086`

The lender launcher starts API Gateway `8090`, Lendora account service `8086`, lender service `8084`, lender FIX adapter `8083`, lifecycle `8085`, market data `8080`, and all three authenticated frontends. The gateway routes lender requests locally and borrower requests to the borrower system IP.

## Borrower system

The borrower launcher starts borrower service `8081` and borrower FIX adapter `8082`. It does not start market data or a separate account database/account service. Borrower market-data calls go to `<LENDER_SYSTEM_IP>:8080`.

Both sides must use the same `--lendora-key` value. Both sides must also use the same Kafka broker IP through `--kafka-ip`.

## FIX sequence mismatch recovery

If the lender or borrower log reports `MsgSeqNum too low` or `MsgSeqNum too high`, stop both FIX adapter windows first. Then run the matching reset command on each system:

```cmd
reset-fix-session.cmd lender
reset-fix-session.cmd borrower
```

Start the lender adapter and wait for it to listen, then start the borrower adapter. This resets only persisted QuickFIX/J sequence stores; it does not delete PostgreSQL databases or Kafka/outbox records. Pending application messages can then be retried through the logged-on session.

## Diagnose a missing MSLA offer

Run from the lender system:

```cmd
diagnose-msla.cmd <LENDER_SYSTEM_IP> <BORROWER_SYSTEM_IP>
```

Check the lender `outbound` queue for `AGREEMENT_OFFERED`, the lender `failures` list for envelope/routing errors, the lender and borrower FIX `status` for `loggedOn`, and the borrower `inbound`/`publications` queues for receipt and Kafka publication. If the lender outbound queue is empty, the lender service did not create or publish the offer outbox event; if the lender queue contains it but borrower inbound is empty, troubleshoot FIX/Kafka adapter delivery; if borrower inbound exists but publications fail, troubleshoot the borrower Kafka listener/broker.

`--lender-ip` sets the external IP used in Lendora, BorrowDesk and LendDesk URLs. It is optional and defaults to `localhost`. Pass the lender system's LAN IP, for example `--lender-ip 10.4.4.140`, when a borrower or another computer must open the websites.
