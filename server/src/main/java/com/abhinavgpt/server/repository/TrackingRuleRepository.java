package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.TrackingRule;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

public interface TrackingRuleRepository extends CrudRepository<TrackingRule, Long> {

    @Query("""
        SELECT EXISTS (
            SELECT 1 FROM tracking_rules
            WHERE NOT track_titles AND source = :source
              AND (lower(app_name) = lower(:app)
                   OR (source = 'browser' AND right(lower(:app), length(app_name) + 1) = '.' || lower(app_name))))
        """)
    boolean hidesTitles(@Param("source") String source, @Param("app") String app);
}
