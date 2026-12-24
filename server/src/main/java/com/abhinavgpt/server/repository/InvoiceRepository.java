package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.InvoiceItem;
import com.abhinavgpt.server.dto.InvoiceRequest;
import com.abhinavgpt.server.dto.InvoiceState;
import com.abhinavgpt.server.dto.Statement;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;

@Repository
public class InvoiceRepository {

    private static final String FIELDS = "id, number, client, project, from_date, to_date, issued_on, due_on, net, tax, currency, billed_id, paid_on, canceled, "
        + "made_period, tax_percent, (SELECT COALESCE(SUM(amount), 0.00) FROM invoice_items WHERE invoice_id = invoices.id) AS items_net";

    private record Item(long invoiceId, String text, BigDecimal quantity, BigDecimal price, BigDecimal amount) {}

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

    public Optional<String> findNumberOf(long billedId) {
        return database.sql("SELECT number FROM invoices WHERE billed_id = ? AND NOT canceled").param(billedId).query(String.class).list().stream().findFirst();
    }

    public Map<Long, List<InvoiceItem>> findItems() {
        return database.sql("SELECT invoice_id, text, quantity, price, amount FROM invoice_items ORDER BY invoice_id, position").query(Item.class).list().stream()
            .collect(Collectors.groupingBy(Item::invoiceId, Collectors.mapping(
                item -> new InvoiceItem(item.text(), item.quantity(), item.price(), item.amount()), Collectors.toList())));
    }

    public List<InvoiceItem> findItems(long id) {
        return database.sql("SELECT text, quantity, price, amount FROM invoice_items WHERE invoice_id = ? ORDER BY position").param(id)
            .query(InvoiceItem.class).list();
    }

    /** The canceled invoices whose hours are not billed again. A change of the hours shows only when one is used again. */
    public Set<Long> findRestorable() {
        return Set.copyOf(database.sql("""
            SELECT i.id FROM invoices i JOIN billed_periods p ON p.id = i.billed_id
            WHERE i.canceled AND NOT EXISTS (SELECT 1 FROM invoices other WHERE other.billed_id = p.id AND NOT other.canceled)
              AND (p.reopened_at IS NULL OR NOT EXISTS (SELECT 1 FROM billed_periods other WHERE other.reopened_at IS NULL AND other.client = p.client
                AND other.started_at < p.ended_at AND other.ended_at > p.started_at
                AND (other.project IS NULL OR p.project IS NULL OR other.project = p.project)))
            """).query(Long.class).list());
    }

    /** True for the payment date of now and the one before it, so that a change can always be undone. */
    public boolean wasPaidOn(long id, LocalDate date) {
        return database.sql("SELECT EXISTS (SELECT 1 FROM invoices WHERE id = ? AND ? IN (paid_on, last_paid_on))").params(id, date).query(Boolean.class).single();
    }

    public long add(InvoiceRequest invoice, Statement statement, long billedId, boolean madePeriod) {
        List<InvoiceItem> items = statement.items();
        long id = database.sql("""
            INSERT INTO invoices (number, client, project, from_date, to_date, issued_on, due_on, net, tax, currency, page, billed_id, made_period, tax_percent)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id
            """).params(invoice.number().strip(), invoice.bill().client(), invoice.bill().project(), invoice.bill().from(), invoice.bill().to(),
            invoice.issuedOn(), invoice.dueOn(), invoice.net(), invoice.tax(), invoice.currency(), invoice.page(), billedId, madePeriod,
            statement.taxPercent()).query(Long.class).single();
        for (int position = 0; position < items.size(); position++) {
            InvoiceItem item = items.get(position);
            database.sql("INSERT INTO invoice_items (invoice_id, position, text, quantity, price, amount) VALUES (?, ?, ?, ?, ?, ?)")
                .params(id, position, item.text(), item.quantity(), item.price(), item.amount()).update();
        }
        return id;
    }

    public void update(long id, InvoiceState state, boolean madePeriod) {
        database.sql("UPDATE invoices SET last_paid_on = COALESCE(paid_on, last_paid_on), paid_on = ?, canceled = ?, made_period = ? WHERE id = ?")
            .params(state.paidOn(), state.canceled(), madePeriod, id).update();
    }

    public void delete(long id) {
        database.sql("DELETE FROM invoices WHERE id = ?").param(id).update();
    }

    public void rename(String from, String to) {
        database.sql("UPDATE invoices SET client = ? WHERE client = ?").params(to, from).update();
    }
}
