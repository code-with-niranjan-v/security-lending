package com.example.lender_service.controller;

import com.example.lender_service.model.Msla;
import com.example.lender_service.service.JsonService;
import tools.jackson.databind.JsonNode;
import com.example.lender_service.repository.BorrowerConnectionRepository;
import com.example.lender_service.repository.InventoryPositionRepository;
import com.example.lender_service.repository.MslaRepository;
import com.example.lender_service.repository.OrganizationRepository;
import com.example.lender_service.repository.SecurityMasterRepository;
import jakarta.servlet.http.HttpServletRequest;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.data.domain.Pageable;
import org.springframework.http.HttpStatus;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@ConditionalOnProperty(name = "lender.version2-mapping.enabled", havingValue = "true")
public class Version2MappingController {
  private final InetAddress[] borrowerAddresses;
  private final String counterparty;
  private final String borrowerFixCompId;
  private final long borrowerOrganization;
  private final BorrowerConnectionRepository connections;
  private final OrganizationRepository organizations;
  private final MslaRepository agreements;
  private final InventoryPositionRepository inventory;
  private final SecurityMasterRepository securities;
  private final Clock clock;
  private final JsonService json;

  public Version2MappingController(
      @Value("${lender.version2-mapping.borrower-host}") String borrowerHost,
      @Value("${lender.version2-mapping.counterparty}") String counterparty,
      @Value("${lender.version2-mapping.borrower-fix-comp-id}") String borrowerFixCompId,
      @Value("${lender.version2-mapping.organization-id}") long borrowerOrganization,
      BorrowerConnectionRepository connections, OrganizationRepository organizations,
      MslaRepository agreements, InventoryPositionRepository inventory,
      SecurityMasterRepository securities, Clock clock, JsonService json) throws UnknownHostException {
    this.borrowerAddresses = InetAddress.getAllByName(borrowerHost);
    this.counterparty = counterparty;
    this.borrowerFixCompId = borrowerFixCompId;
    this.borrowerOrganization = borrowerOrganization;
    this.connections = connections;
    this.organizations = organizations;
    this.agreements = agreements;
    this.inventory = inventory;
    this.securities = securities;
    this.clock = clock;
    this.json = json;
  }

  public record Security(long lenderId, String symbol, String name, String assetType) {}
  public record Mapping(long organizationId, String lenderExternalId, String borrowerFixCompId,
                        String borrowerReference, long mslaId, String mslaReference,
                        LocalDate effectiveDate, LocalDate expiryDate, String currency,
                        Map<String, Security> securities, Long offeredAgreementId, JsonNode offerTerms) {}

  @GetMapping("/internal/version2/locate-mapping")
  @Transactional(readOnly = true)
  public Mapping mapping(HttpServletRequest request) throws UnknownHostException {
    var remote = InetAddress.getByName(request.getRemoteAddr());
    if (Arrays.stream(borrowerAddresses).noneMatch(remote::equals)) {
      throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Request did not come from the configured borrower host");
    }

    var matching = connections.findByExternalIdAndBorrowerOrganizationIdAndActiveTrue(counterparty, borrowerOrganization);
    var linked = matching.stream().filter(row -> row.getVersion2OrganizationReference() != null).toList();
    var connection = only(linked.isEmpty() ? matching : linked,
        "Expected one active lender connection for this Version 2 borrower");
    var organization = organizations.findById(connection.getOrganizationId()).orElseThrow();
    var today = LocalDate.now(clock.withZone(ZoneId.of("Asia/Kolkata")));
    var all = agreements.findByOrganizationIdAndConnectionId(organization.getId(), connection.getId());
    var active = all.stream()
        .filter(row -> "ACTIVE".equals(row.getStatus()) && row.getBorrowerMslaId() != null
            && !row.getEffectiveDate().isAfter(today) && !row.getExpiryDate().isBefore(today))
        .toList();
    if (active.isEmpty()) {
      var offers = all.stream().filter(row ->
          "OFFERED".equals(row.getStatus()) && !row.getExpiryDate().isBefore(today)).toList();
      var offer = only(offers, "Expected one MSLA offer or active agreement");
      return new Mapping(borrowerOrganization, organization.getExternalId(), borrowerFixCompId,
          connection.getVersion2OrganizationReference(), offer.getId(), offer.getNumber(),
          offer.getEffectiveDate(), offer.getExpiryDate(), "INR", Map.of(),
          offer.getId(), json.tree(offer.getTerms()));
    }
    Msla agreement = only(active, "Expected one effective MSLA with a borrower MSLA ID");

    var securityIds = inventory.findByOrganizationId(organization.getId(), Pageable.unpaged()).stream()
        .map(row -> row.getSecurityId()).toList();
    var eligible = securities.findAllById(securityIds).stream()
        .filter(row -> row.getIsin() != null && row.getIsin().matches("[A-Z0-9]{12}"))
        .toList();
    String currency = only(eligible.stream().map(row -> row.getCurrency()).distinct().toList(),
        "Expected securities in one currency for automatic Version 2 mapping");
    var entries = new LinkedHashMap<String, Security>();
    for (var row : eligible) {
      var previous = entries.putIfAbsent(row.getIsin(),
          new Security(row.getId(), row.getSymbol(), row.getName(), "EQUITY"));
      if (previous != null) throw conflict("Multiple lender securities share ISIN " + row.getIsin());
    }
    return new Mapping(borrowerOrganization, organization.getExternalId(), borrowerFixCompId,
        connection.getVersion2OrganizationReference(), agreement.getBorrowerMslaId(),
        agreement.getNumber(), agreement.getEffectiveDate(), agreement.getExpiryDate(), currency, entries, null, null);
  }

  private <T> T only(List<T> values, String message) {
    if (values.size() != 1) throw conflict(message);
    return values.get(0);
  }

  private ResponseStatusException conflict(String message) {
    return new ResponseStatusException(HttpStatus.CONFLICT, message);
  }
}
