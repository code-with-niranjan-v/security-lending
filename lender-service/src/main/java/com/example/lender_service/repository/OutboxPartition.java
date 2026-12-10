package com.example.lender_service.repository;

public record OutboxPartition(String topic, String partitionKey) {}