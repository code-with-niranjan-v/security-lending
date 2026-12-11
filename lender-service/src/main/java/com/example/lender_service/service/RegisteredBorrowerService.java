package com.example.lender_service.service;

import static com.example.lender_service.service.Checks.*;

import com.example.lender_service.dto.BorrowerConnectionRequest;
import com.example.lender_service.model.BorrowerConnection;
import com.example.lender_service.repository.BorrowerConnectionRepository;
import java.util.*;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class RegisteredBorrowerService {

  private final RegisteredBorrowerClient registry;
  private final ObjectProvider<Version2BorrowerDirectory> version2;
  private final BorrowerConnectionRepository connections;
  private final DirectoryService directory;
  private final TenantService tenants;
  private final String institution;

  public RegisteredBorrowerService(
    RegisteredBorrowerClient registry,
    ObjectProvider<Version2BorrowerDirectory> version2,
    BorrowerConnectionRepository connections,
    DirectoryService directory,
    TenantService tenants,
    @Value(
      "${lendora.borrower-institution-id:BORROWER_DEMO}"
    ) String institution
  ) {
    this.registry = registry;
    this.version2 = version2;
    this.connections = connections;
    this.directory = directory;
    this.tenants = tenants;
    this.institution = institution;
  }

  @Transactional(readOnly = true)
  public Map<String, Object> available(long org) {
    tenants.exists(org);
    var external = version2.getIfAvailable();
    var registered = external == null ? registry.list() : external.list();
    var connectedIds = new HashSet<Long>();
    connections
      .findByOrganizationId(org)
      .forEach(c -> connectedIds.add(c.getBorrowerOrganizationId()));
    var available = external == null
      ? registered.stream().filter(b -> !connectedIds.contains(b.borrowerOrganizationId())).toList()
      : external.isLinked(connections) ? List.of() : registered;
    return Map.of(
      "content",
      available,
      "totalRegistered",
      registered.size(),
      "alreadyConnected",
      registered.size() - available.size(),
      "source",
      external == null ? "LENDORA" : "VERSION2"
    );
  }

  @Transactional
  public BorrowerConnection connect(long org, long directoryId) {
    tenants.exists(org);
    var external = version2.getIfAvailable();
    var borrower = external == null ? registry.find(directoryId) : external.find(directoryId);
    String counterparty = external == null ? institution : external.counterparty();
    tenants.lock(org);
    var existing = connections
      .findByOrganizationId(org)
      .stream()
      .filter(
        c -> c.getBorrowerOrganizationId() == borrower.borrowerOrganizationId()
      )
      .findFirst();
    if (existing.isPresent()) {
      var connection = existing.get();
      require(
        Boolean.TRUE.equals(connection.getActive()),
        "Borrower already has an inactive connection. Review the existing connection instead."
      );
      if (external != null) {
        require(counterparty.equals(connection.getExternalId()), "The borrower organization ID belongs to another connection");
        if (connection.getVersion2OrganizationReference() == null) {
          require(!external.isLinked(connections), "This Version 2 FIX route already has a linked borrower");
          connection.linkVersion2(borrower.registrationNumber());
          connection.setName(borrower.name());
        } else {
          require(connection.getVersion2OrganizationReference().equals(borrower.registrationNumber()),
              "This Version 2 FIX route already has a linked borrower");
        }
      }
      return connection;
    }
    require(
      !counterparty.isBlank() && counterparty.length() <= 100,
      "Borrower transport institution is not configured"
    );
    if (external != null) {
      require(!external.isLinked(connections), "This Version 2 FIX route already has a linked borrower");
    }
    var connection = directory.connect(org, new BorrowerConnectionRequest(
        counterparty, borrower.borrowerOrganizationId(), borrower.name()));
    if (external != null) connection.linkVersion2(borrower.registrationNumber());
    return connection;
  }
}
