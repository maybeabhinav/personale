package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.InvoiceRequest;
import com.abhinavgpt.server.dto.InvoiceState;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public class InvoiceRepository {

    private static final String FIELDS = "id, number, client, project, from_date, to_date, issued_on, due_on, net, tax, currency, billed_id, paid_on, canceled";

    private final JdbcClient database;

    public InvoiceRepository(JdbcClient database) {
        this.database = database;
    }

    public List<Invoice> findAll() {
        return database.sql("SELECT " + FIELDS + " FROM invoices ORDER BY issued_on DESC, id DESC").query(Invoice.class).list();
    }

    public Optional<Invoice> find(long id) {
        return database.sql("SELECT " + FIELDS + " FROM invoices WHERE id = ?").param(id).query(Invoice.class).optional();
    }

    public Optional<String> findPage(long id) {
        return database.sql("SELECT page FROM invoices WHERE id = ?").param(id).query(String.class).optional();
    }

    public boolean hasNumber(String number) {
        return database.sql("SELECT EXISTS (SELECT 1 FROM invoices WHERE lower(number) = lower(?))").param(number).query(Boolean.class).single();
    }

    public boolean holds(long billedId) {
        return database.sql("SELECT EXISTS (SELECT 1 FROM invoices WHERE billed_id = ? AND NOT canceled)").param(billedId).query(Boolean.class).single();
    }

    public long add(InvoiceRequest invoice, long billedId) {
        return database.sql("""
            INSERT INTO invoices (number, client, project, from_date, to_date, issued_on, due_on, net, tax, currency, page, billed_id)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id
            """).params(invoice.number().strip(), invoice.bill().client(), invoice.bill().project(), invoice.bill().from(), invoice.bill().to(),
            invoice.issuedOn(), invoice.dueOn(), invoice.net(), invoice.tax(), invoice.currency(), invoice.page(), billedId).query(Long.class).single();
    }

    public void update(long id, InvoiceState state) {
        database.sql("UPDATE invoices SET paid_on = ?, canceled = ? WHERE id = ?").params(state.paidOn(), state.canceled(), id).update();
    }

    public void delete(long id) {
        database.sql("DELETE FROM invoices WHERE id = ?").param(id).update();
    }

    public void rename(String from, String to) {
        database.sql("UPDATE invoices SET client = ? WHERE client = ?").params(to, from).update();
    }
}
