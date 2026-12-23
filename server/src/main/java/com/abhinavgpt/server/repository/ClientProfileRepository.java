package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.ClientProfile;
import org.springframework.data.jdbc.repository.query.Modifying;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.math.BigDecimal;

public interface ClientProfileRepository extends CrudRepository<ClientProfile, String> {

    @Modifying
    @Query("""
        INSERT INTO client_profiles (client, rate, monthly_hours, archived)
        VALUES (:client, :rate, :monthlyHours, :archived)
        ON CONFLICT (client) DO UPDATE
        SET rate = excluded.rate, monthly_hours = excluded.monthly_hours, archived = excluded.archived
        """)
    void upsert(@Param("client") String client, @Param("rate") BigDecimal rate,
                @Param("monthlyHours") BigDecimal monthlyHours, @Param("archived") boolean archived);

    @Modifying
    @Query("UPDATE client_profiles SET client = :to WHERE client = :from")
    void rename(@Param("from") String from, @Param("to") String to);
}
