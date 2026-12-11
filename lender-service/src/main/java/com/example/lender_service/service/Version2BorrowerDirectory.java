package com.example.lender_service.service;

import com.example.lender_service.repository.BorrowerConnectionRepository;
import com.example.lender_service.service.RegisteredBorrowerClient.BorrowerEntry;
import java.util.Arrays;
import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.http.HttpStatus;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.server.ResponseStatusException;

@Service
@ConditionalOnProperty(name = "lender.version2-mapping.enabled", havingValue = "true")
public class Version2BorrowerDirectory {
  private final RestClient client;
  private final long organizationId;
  private final String counterparty;

  public Version2BorrowerDirectory(
      @Value("${lender.version2-mapping.borrower-host}") String borrowerHost,
      @Value("${lender.version2-mapping.organization-id}") long organizationId,
      @Value("${lender.version2-mapping.counterparty}") String counterparty) {
    var factory = new SimpleClientHttpRequestFactory();
    factory.setConnectTimeout(2000);
    factory.setReadTimeout(5000);
    this.client = RestClient.builder().baseUrl("http://" + borrowerHost + ":8082")
        .requestFactory(factory).build();
    this.organizationId = organizationId;
    this.counterparty = counterparty;
  }

  public record Organization(long directoryId, String reference, String name) {}

  public List<BorrowerEntry> list() {
    try {
      var borrowers = client.get().uri("/internal/version2/borrower-organization")
          .retrieve().body(Organization[].class);
      if (borrowers == null) return List.of();
      return Arrays.stream(borrowers).map(this::entry).toList();
    } catch (RestClientException error) {
      throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
          "Cannot read the Version 2 directory. Start the borrower launcher and check connectivity to its port 8082.", error);
    }
  }

  private BorrowerEntry entry(Organization borrower) {
    if (borrower.directoryId() <= 0 || borrower.reference() == null
        || borrower.reference().isBlank() || borrower.reference().length() > 80
        || borrower.name() == null || borrower.name().isBlank() || borrower.name().length() > 160) {
      throw new ResponseStatusException(HttpStatus.BAD_GATEWAY, "Invalid Version 2 borrower directory response");
    }
    return new BorrowerEntry(borrower.directoryId(), organizationId, borrower.name(),
        borrower.reference(), "—", "—", "BORROWER");
  }

  public boolean isLinked(BorrowerConnectionRepository connections) {
    return connections.findByExternalIdAndBorrowerOrganizationIdAndActiveTrue(counterparty, organizationId)
        .stream().anyMatch(connection -> connection.getVersion2OrganizationReference() != null);
  }

  public BorrowerEntry find(long id) {
    return list().stream().filter(row -> row.directoryId() == id).findFirst()
        .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND,
            "The Version 2 borrower organization is no longer available"));
  }

  public String counterparty() {
    return counterparty;
  }
}
