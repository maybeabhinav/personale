package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.TimesheetNote;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.time.LocalDate;
import java.util.List;

@Repository
public class TimesheetNoteRepository {

    private final JdbcClient database;

    public TimesheetNoteRepository(JdbcClient database) {
        this.database = database;
    }

    public List<TimesheetNote> find(String client, LocalDate from, LocalDate to) {
        return database.sql("SELECT client, project, date, note FROM timesheet_notes WHERE client = ? AND date BETWEEN ? AND ?")
            .params(client, from, to).query(TimesheetNote.class).list();
    }

    public void save(TimesheetNote note) {
        database.sql("""
            INSERT INTO timesheet_notes (client, project, date, note) VALUES (:client, :project, :date, :note)
            ON CONFLICT (client, project, date) DO UPDATE SET note = excluded.note
            """).paramSource(note).update();
    }

    public void delete(TimesheetNote note) {
        database.sql("DELETE FROM timesheet_notes WHERE client = ? AND project = ? AND date = ?")
            .params(note.client(), note.project(), note.date()).update();
    }

    public void rename(String from, String to) {
        database.sql("UPDATE timesheet_notes SET client = ? WHERE client = ?").params(to, from).update();
    }
}
