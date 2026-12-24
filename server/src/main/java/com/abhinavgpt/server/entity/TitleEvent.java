package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

@Table("title_events")
public record TitleEvent(@Id Long id, String bundleId, String title, String enrichedContext, String threadId, Instant timestamp) {}
