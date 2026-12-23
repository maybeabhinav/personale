package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.TrackingRule;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface TrackingRuleRepository extends CrudRepository<TrackingRule, Long> {

    @Query("""
        SELECT EXISTS (
            SELECT 1 FROM tracking_rules
            WHERE NOT track_titles AND source = 'browser'
              AND right('.' || lower(:domain), length(app_name) + 1) = '.' || lower(app_name))
        """)
    boolean hidesWebsiteTitles(@Param("domain") String domain);

    @Query("""
        SELECT EXISTS (
            SELECT 1 FROM tracking_rules
            WHERE NOT track_titles
              AND ((source = 'macos' AND lower(app_name) IN (lower(:appName), lower(:bundleId)))
                   OR (source = 'browser' AND :isBrowser)))
        """)
    boolean hidesAppTitles(@Param("appName") String appName, @Param("bundleId") String bundleId,
                           @Param("isBrowser") boolean isBrowser);

    Optional<TrackingRule> findFirstBySourceAndAppNameIgnoreCase(String source, String appName);

    List<TrackingRule> findBySourceAndAppNameIgnoreCase(String source, String appName);
}
