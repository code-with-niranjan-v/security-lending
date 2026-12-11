package com.example.lender_service;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

import com.example.lender_service.dto.BorrowerConnectionRequest;
import com.example.lender_service.model.BorrowerConnection;
import com.example.lender_service.repository.BorrowerConnectionRepository;
import com.example.lender_service.service.DirectoryService;
import com.example.lender_service.service.RegisteredBorrowerClient;
import com.example.lender_service.service.RegisteredBorrowerService;
import com.example.lender_service.service.TenantService;
import com.example.lender_service.service.Version2BorrowerDirectory;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.web.server.ResponseStatusException;

class Version2BorrowerOnboardingTest {
  @Test
  void directoryShowsNewBorrowerAndLinksOnlyTheSelectedOrganization() {
    var nativeDirectory = mock(RegisteredBorrowerClient.class);
    var version2Directory = mock(Version2BorrowerDirectory.class);
    @SuppressWarnings("unchecked")
    ObjectProvider<Version2BorrowerDirectory> provider = mock(ObjectProvider.class);
    when(provider.getIfAvailable()).thenReturn(version2Directory);
    var connections = mock(BorrowerConnectionRepository.class);
    var directory = mock(DirectoryService.class);
    var service = new RegisteredBorrowerService(
        nativeDirectory, provider, connections, directory, mock(TenantService.class), "DEMO");
    var first = new RegisteredBorrowerClient.BorrowerEntry(101, 1, "New firm", "BOR-1", "—", "—", "BORROWER");
    var second = new RegisteredBorrowerClient.BorrowerEntry(102, 1, "Other firm", "BOR-2", "—", "—", "BORROWER");
    when(version2Directory.list()).thenReturn(List.of(), List.of(first, second));
    when(version2Directory.find(101)).thenReturn(first);
    when(version2Directory.find(102)).thenReturn(second);
    when(version2Directory.counterparty()).thenReturn("BORROWER_DEMO");
    var connection = new BorrowerConnection();
    connection.setActive(true);
    connection.setExternalId("BORROWER_DEMO");
    connection.setBorrowerOrganizationId(1L);
    when(directory.connect(7L, new BorrowerConnectionRequest("BORROWER_DEMO", 1, "New firm")))
        .thenReturn(connection);

    assertEquals(List.of(), service.available(7).get("content"));
    assertEquals(List.of(first, second), service.available(7).get("content"));
    assertEquals("BOR-1", service.connect(7, 101).getVersion2OrganizationReference());
    assertEquals("BORROWER_DEMO|1", connection.getVersion2RouteKey());
    when(connections.findByOrganizationId(7L)).thenReturn(List.of(connection));
    assertSame(connection, service.connect(7, 101));
    assertThrows(ResponseStatusException.class, () -> service.connect(7, 102));
    verifyNoInteractions(nativeDirectory);
    verify(directory).connect(7L, new BorrowerConnectionRequest("BORROWER_DEMO", 1, "New firm"));
  }
}
