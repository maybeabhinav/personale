package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.ClientProfile;
import org.springframework.data.jdbc.repository.query.Modifying;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.math.BigDecimal;
import java.util.Set;

public interface ClientProfileRepository extends CrudRepository<ClientProfile, String> {

    @Modifying
    @Query("""
        INSERT INTO client_profiles (client, rate, monthly_hours, archived, address, currency, tax_percent, due_days, invoice_note, invoice_layout)
        VALUES (:client, :rate, :monthlyHours, :archived, :address, :currency, :taxPercent, :dueDays, :invoiceNote, :invoiceLayout)
        ON CONFLICT (client) DO UPDATE
        SET rate = excluded.rate, monthly_hours = excluded.monthly_hours, archived = excluded.archived,
            address = excluded.address, currency = excluded.currency, tax_percent = excluded.tax_percent,
            due_days = excluded.due_days, invoice_note = excluded.invoice_note, invoice_layout = excluded.invoice_layout
        """)
    void upsert(@Param("client") String client, @Param("rate") BigDecimal rate,
                @Param("monthlyHours") BigDecimal monthlyHours, @Param("archived") boolean archived,
                @Param("address") String address, @Param("currency") String currency,
                @Param("taxPercent") BigDecimal taxPercent, @Param("dueDays") Integer dueDays,
                @Param("invoiceNote") String invoiceNote, @Param("invoiceLayout") String invoiceLayout);

    @Query("SELECT client FROM client_profiles WHERE archived")
    Set<String> findArchived();

    @Modifying
    @Query("UPDATE client_profiles SET client = :to WHERE client = :from")
    void rename(@Param("from") String from, @Param("to") String to);
}
