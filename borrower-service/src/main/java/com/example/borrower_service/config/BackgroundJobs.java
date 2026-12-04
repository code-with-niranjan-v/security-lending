package com.example.borrower_service.config;

import static com.example.borrower_service.repository.BorrowerRepository.*;

import com.example.borrower_service.model.*;
import com.example.borrower_service.repository.BorrowerRepository;
import com.example.borrower_service.service.*;

import lombok.RequiredArgsConstructor;

import org.slf4j.*;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.data.domain.Sort;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
@RequiredArgsConstructor
@ConditionalOnProperty(name = "borrower.jobs-enabled", havingValue = "true", matchIfMissing = true)
public class BackgroundJobs {
    private static final Logger log = LoggerFactory.getLogger(BackgroundJobs.class);
    private final BorrowerRepository db;
    private final TradingService trading;
    private final MarketService market;
    private final OutboxService outbox;
    private final PaymentService payments;

    @Scheduled(fixedDelayString = "${borrower.outbox-poll-ms:2000}")
    public void outbox() {
        for (var r : outbox.pending())
            try {
                outbox.publish(n(r, "id"));
            } catch (Exception e) {
                log.warn("Outbox event {} remains pending: {}", r.get("id"), e.getMessage());
            }
    }

    @Scheduled(fixedDelayString = "${borrower.return-fee-repair-poll-ms:10000}")
    public void resumeSettledReturnFees() {
        for (var r : db.rows(PaymentRequest.class, eq("type", "FEE"), eq("status", "PENDING"))) {
            if (r.get("loan_return_id") == null) continue;
            try { payments.resumeSettledReturnFee(n(r, "organization_id"), n(r, "id")); }
            catch (Exception e) { log.warn("Return fee payment {} remains pending: {}", r.get("id"), e.getMessage()); }
        }
    }

    @Scheduled(initialDelayString = "${borrower.market-import-initial-delay-ms:5000}", fixedDelayString = "${borrower.market-import-poll-ms:300000}")
    public void importSecurities() {
        try {
            int imported = market.importSecurities();
            log.info("Imported or refreshed {} securities from centralized market data", imported);
        } catch (Exception e) {
            log.warn("Centralized security import failed: {}", e.getMessage());
        }
    }

    @Scheduled(fixedDelayString = "${borrower.market-poll-ms:60000}")
    public void prices() {
        for (var s :
                db.rows(SecurityMaster.class, Sort.by(Sort.Order.asc("id")), Integer.MAX_VALUE))
            try {
                market.refresh(n(s, "id"));
            } catch (Exception e) {
                log.warn("Market refresh {} failed: {}", s.get("id"), e.getMessage());
            }
    }

    @Scheduled(fixedDelayString = "${borrower.order-poll-ms:5000}")
    public void orders() {
        for (var r :
                db.rows(
                        TradeOrder.class,
                        Sort.by(Sort.Order.asc("id")),
                        Integer.MAX_VALUE,
                        eq("status", "PENDING")))
            try {
                trading.match(n(r, "organization_id"), n(r, "id"));
            } catch (Exception e) {
                log.warn("Order {} remains pending: {}", r.get("id"), e.getMessage());
            }
    }
}
