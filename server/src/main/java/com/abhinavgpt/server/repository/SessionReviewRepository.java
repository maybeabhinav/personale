package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.SessionReview;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;

public interface SessionReviewRepository extends CrudRepository<SessionReview, String> {

    @Query("SELECT DISTINCT block_date FROM session_reviews WHERE title <> '' AND block_date BETWEEN :from AND :to")
    List<LocalDate> findTitledDates(@Param("from") LocalDate from, @Param("to") LocalDate to);

    @Query("SELECT * FROM session_reviews WHERE block_date = :date")
    List<SessionReview> findByBlockDate(@Param("date") LocalDate date);
}
