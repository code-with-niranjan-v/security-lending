# Start borrower and lender systems separately

The lender system hosts the centralized Lendora account service, Lendora UI, BorrowDesk and LendDesk. The borrower system starts only borrower backend components and reaches the lender-hosted account service through `--ip`.

## Shared infrastructure

- Start PostgreSQL on port `5432` on both systems.
- Create `lendora_db` and all lender databases on the lender system.
- Create all borrower databases on the borrower system.
- Start one shared Kafka broker and expose it on port `9092`. Set its advertised address to the broker machine's LAN IP or a hostname both machines can resolve.
- For the bundled broker, launch `kafka-ui-portal\start-portal.cmd <KAFKA_SYSTEM_IP>` on the Kafka machine. Start the broker in the portal and create the lending topics using the lending preset. If the broker was already running with a different advertised address, restart the broker after relaunching the portal.
- Allow the required service ports through Windows Firewall on the hosts running them, including gateway `8090`, FIX `9876`, and Kafka `9092`.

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

Both sides must use the same `--lendora-key` value and connect to the same Kafka cluster. When Kafka runs on the lender machine and you supply its LAN IP with `--lender-ip`, you can omit `--kafka-ip` on both sides. The lender defaults to `--lender-ip` and the borrower defaults to its lender peer (`--ip`). If Kafka is on a separate machine, pass its address to both scripts with `--kafka-ip`.

Before starting services, both scripts read Kafka metadata, check the advertised broker endpoints, and verify that the core lending topics exist and have partition leaders. Compare the printed cluster IDs if you suspect the systems are using different brokers. The borrower launcher also waits for the FIX session to log on before reporting readiness.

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

## Lendora lender with a Version 2 borrower

Use `integration/version2-borrower-fix` here and `integration/lendora-lender-fix`
in Security-lending-version2. Start each side's Kafka locally and provision
its topics. The FIX acceptor on TCP `9876` is the cross-machine connection.
Use a dedicated borrower connection and an active agreement with a mapped
borrower MSLA ID.

On the lender machine, run from the Lendora checkout in Windows Command Prompt.

```cmd
start-version2-lender.cmd
```

The branch includes `config/version2-lender.psd1` with lender host
`10.4.0.138` and borrower host `10.4.0.185`. Update those addresses if the
machines change. Blank or omitted FIX and Kafka settings use
the demo borrower connection `BORROWER_DEMO`, borrower organization ID `1`,
FIX CompID `VERSION2_BORROWER`, and local Kafka.

If the registered borrower connection has different IDs, override them in
the config. The borrower YAML's `organization-id` must match the lender-side
borrower organization ID, and the FIX CompID must match the borrower
adapter's sender CompID.

In this mode the lender uses `localhost:9092` by default and starts LendDesk
and the lender backends. The Version 2 repo provides its own borrower UI.
Follow `LENDORA_LOCATE_INTEGRATION.md` in Version 2 for the borrower adapter
profile, mapping, and launch command. This lender launcher also sends a
`LOAN_APPROVED` confirmation before settlement so the Version 2 borrower
can show both stages. A LendDesk operator confirms receipt of cash collateral
before settling the loan.

The borrower launcher fetches the automatic mapping directly on lender HTTP
port `8084`. The endpoint is enabled by `start-version2-lender.cmd` and
accepts requests only from the configured borrower address. It requires
one active matching borrower connection, one effective MSLA with a borrower
MSLA ID, and inventory with unique ISINs in one currency.

With the Version 2 launcher running, **Add borrower** in LendDesk reads the
Version 2 borrower directory directly on the configured borrower host's TCP
port `8082`. Signing up in Version 2 makes the organization available in the
picker. Selecting it links the organization to the configured FIX route.
Send the MSLA offer from LendDesk. Restart Version 2 to review and accept the
offer over FIX. Once the agreement is active and lender inventory is available,
restart the borrower to load the active lending workspace.
