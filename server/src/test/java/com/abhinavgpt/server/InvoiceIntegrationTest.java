package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

class InvoiceIntegrationTest extends ApiIntegrationTest {

    private static final String JANUARY = "\"client\":\"Acme\",\"from\":\"2026-01-01\",\"to\":\"2026-01-31\",\"dayStartHour\":0,\"rounding\":0";
    private static final String BILL = "{" + JANUARY + "}";
    private static final String STATEMENT = "/api/clients/statement?client=Acme&from=2026-01-01&to=2026-01-31&currency=€&taxPercent=19";
    private static final String BILLING = "/api/clients/billing?from=2026-01-01&to=2026-01-31&currency=€&taxPercent=19";
    private static final String LIST = "/api/invoices?today=2026-02-20";
    private static final String ITEMS = """
        [{"text":"Hosting","quantity":1.5,"price":49.99},{"text":"Discount","quantity":1,"price":-20}]""";

    @BeforeEach
    void recordAMonth() throws Exception {
        clear();
        profile("\"rate\":90,\"projectRates\":{\"Shop\":120}");
        add("Notes", "Acme", null, at("2026-01-05", 8, 0), at("2026-01-05", 8, 20));
        add("Cart", "Acme", "Shop", at("2026-01-05", 9, 0), at("2026-01-05", 10, 10));
        add("Checkout", "Acme", "Shop", at("2026-01-06", 9, 0), at("2026-01-06", 9, 50));
    }

    private void profile(String fields) throws Exception {
        call(204, "PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"archived\":false," + fields + "}");
    }

    private static String invoice(String number, String due, Object net, Object tax, String more) {
        return """
            {"number":"%s","bill":%s,"issuedOn":"2026-02-01","dueOn":%s,"net":%s,"tax":%s,"taxPercent":19,"currency":"€","page":"x"%s}"""
            .formatted(number, BILL, due, net, tax, more);
    }

    private int create(String number, String due) throws Exception {
        String statement = read(STATEMENT);
        return value(call(200, "POST", "/api/invoices", invoice(number, due, value(statement, "$.net"), value(statement, "$.tax"), "")), "$.id");
    }

    private void cancel(int id, boolean canceled, int status) throws Exception {
        call(status, "PUT", "/api/invoices/" + id, "{\"paidOn\":null,\"canceled\":" + canceled + "}");
    }

    private int billedPeriods() throws Exception {
        return value(read("/api/clients/billed"), "$.length()");
    }

    @Test
    void anInvoiceThatGoesReopensOnlyThePeriodItMade() throws Exception {
        call(200, "POST", "/api/clients/billed", BILL);
        String before = read("/api/clients/billed");
        call(204, "DELETE", "/api/invoices/" + create("1", "\"2026-02-15\""), "");
        assertThat(read("/api/clients/billed")).isEqualTo(before);
        int second = create("2", "\"2026-02-15\"");
        cancel(second, true, 200);
        assertThat(read("/api/clients/billed")).isEqualTo(before);
        cancel(second, false, 200);
        database.sql("UPDATE invoices SET made_period = DEFAULT").update();
        call(204, "DELETE", "/api/invoices/" + second, "");
        assertThat(billedPeriods()).isZero();
    }

    @Test
    void aPeriodStaysBilledWhileAnInvoiceHoldsIt() throws Exception {
        int id = create("2026-4", "null");
        int period = value(read("/api/clients/billed"), "$[0].id");
        assertThat(call(409, "DELETE", "/api/clients/billed/" + period, "")).isEqualTo("Invoice 2026-4 holds this period. Cancel it first.");
        cancel(id, true, 200);
        assertThat(billedPeriods()).isZero();
    }

    @Test
    void aCanceledInvoiceIsUsedAgainOnlyWhileItsHoursAreFree() throws Exception {
        int first = create("1", "null");
        cancel(first, true, 200);
        assertThat(ApiIntegrationTest.<Boolean>value(read(LIST), "$[0].restorable")).isTrue();
        cancel(first, false, 200);
        cancel(first, true, 200);
        String added = add("Late", "Acme", null, at("2026-01-07", 9, 0), at("2026-01-07", 10, 0));
        cancel(first, false, 409);
        call(204, "POST", "/api/clients/entries/undo", added);
        assertThat(ApiIntegrationTest.<Boolean>value(read(LIST), "$[0].restorable")).isTrue();

        create("2", "null");
        String list = read(LIST);
        assertThat(ApiIntegrationTest.<List<Boolean>>value(list, "$[*].restorable")).containsExactly(false, false);
        cancel(first, false, 409);
        assertThat(billedPeriods()).isEqualTo(1);
    }

    @Test
    void undoOfASecondInvoiceKeepsTheFirstOne() throws Exception {
        int first = create("1", "null");
        int seconds = value(read("/api/clients/billed"), "$[0].seconds");
        cancel(first, true, 200);
        call(204, "DELETE", "/api/invoices/" + create("2", "null"), "");
        call(204, "DELETE", "/api/clients/billed/" + value(call(200, "POST", "/api/clients/billed", BILL), "$.id"), "");
        assertThat(ApiIntegrationTest.<Boolean>value(read(LIST), "$[0].restorable")).isTrue();
        cancel(first, false, 200);
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/clients/billed"), "$[*].seconds")).containsExactly(seconds);
    }

    @Test
    void aCancelTakesBackOnlyTheLastStep() throws Exception {
        int period = value(call(200, "POST", "/api/clients/billed", BILL), "$.id");
        int id = create("1", "null");
        cancel(id, true, 200);
        call(204, "DELETE", "/api/clients/billed/" + period, "");
        cancel(id, false, 200);
        cancel(id, true, 200);
        assertThat(billedPeriods()).isZero();

        call(200, "POST", "/api/clients/billed/" + period + "/restore", "");
        cancel(id, false, 200);
        cancel(id, true, 200);
        assertThat(billedPeriods()).isEqualTo(1);
    }

    @Test
    void theTaxIsAlwaysChecked() throws Exception {
        String request = invoice("1", "null", 269.7, 51.24, "").replace("\"taxPercent\":19,", "");
        call(409, "POST", "/api/invoices", request);
        profile("\"rate\":90,\"projectRates\":{\"Shop\":120},\"taxPercent\":19");
        assertThat(ApiIntegrationTest.<Integer>value(call(200, "POST", "/api/invoices", request), "$.taxPercent")).isEqualTo(19);
    }

    @Test
    void aPaymentDateFollowsTheRealClockAndItsRemovalCanBeUndone() throws Exception {
        String path = "/api/invoices/" + create("1", "null") + "?today=2999-01-01";
        String paid = "{\"paidOn\":%s,\"canceled\":false}";
        call(400, "PUT", path, paid.formatted("\"" + java.time.LocalDate.now().plusDays(2) + "\""));
        call(200, "PUT", path, paid.formatted("\"" + java.time.LocalDate.now() + "\""));
        database.sql("UPDATE invoices SET paid_on = '2025-06-01', last_paid_on = NULL").update();
        call(200, "PUT", path, paid.formatted("null"));
        assertThat(ApiIntegrationTest.<String>value(call(200, "PUT", path, paid.formatted("\"2025-06-01\"")), "$.paidOn")).isEqualTo("2025-06-01");
        call(400, "PUT", path, paid.formatted("\"2025-06-02\""));
    }

    @Test
    void inputThatCannotBeStoredIsABadRequest() throws Exception {
        String nul = "\\" + "u0000";
        call(200, "GET", STATEMENT + "&items[99999].text=a", "");
        call(400, "POST", "/api/invoices", invoice("1", "null", 270.7, 51.43, ",\"items\":[{\"text\":\"a" + nul + "\",\"quantity\":1,\"price\":1}]"));
        call(400, "PUT", "/api/clients/profiles", "{\"client\":\"A" + nul + "\",\"archived\":false}");
        call(400, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"A%s\"}]".formatted(at("2026-01-05", 9, 0), at("2026-01-05", 9, 5), nul));
        call(400, "GET", "/api/pomodoro?date=abc", "");
        for (String day : List.of("-5000-01-01", "+999999999-12-31")) {
            call(400, "POST", "/api/invoices", invoice("1", "null", 269.7, 51.24, "").replace("2026-02-01", day));
        }
        call(400, "POST", "/api/invoices", invoice("1", "\"+999999999-12-31\"", 269.7, 51.24, ""));
        assertThat(billedPeriods()).isZero();
    }

    @Test
    void theServerDecidesTheStateOfAnInvoice() throws Exception {
        int id = create("1", "null");
        assertThat(ApiIntegrationTest.<Object>value(read(LIST), "$[0].dueOn")).isNull();
        for (String[] due : List.of(new String[]{"NULL", "open"}, new String[]{"'2026-02-01'", "open"}, new String[]{"'2026-02-20'", "open"},
            new String[]{"'2026-02-19'", "overdue"})) {
            database.sql("UPDATE invoices SET due_on = " + due[0]).update();
            assertThat(ApiIntegrationTest.<String>value(read(LIST), "$[0].state")).as(due[0]).isEqualTo(due[1]);
        }
        String summary = read("/api/invoices/summary?today=2026-02-20");
        double gross = value(read(LIST), "$[0].gross");
        assertThat(ApiIntegrationTest.<Double>value(summary, "$[0].open")).isEqualTo(gross);
        assertThat(ApiIntegrationTest.<Double>value(summary, "$[0].overdue")).isEqualTo(gross);
        assertThat(ApiIntegrationTest.<Integer>value(summary, "$[0].overdueCount")).isEqualTo(1);

        String paid = "{\"paidOn\":\"%s\",\"canceled\":false}";
        for (String day : List.of("2026-01-31", "2026-02-21")) call(400, "PUT", "/api/invoices/" + id + "?today=2026-02-20", paid.formatted(day));
        assertThat(ApiIntegrationTest.<String>value(call(200, "PUT", "/api/invoices/" + id + "?today=2026-02-20", paid.formatted("2026-02-13")), "$.state")).isEqualTo("paid");
        assertThat(read("/api/invoices/summary?today=2026-02-20")).isEqualTo("[]");
        call(400, "POST", "/api/invoices", invoice("2", "\"2026-01-31\"", 1, 1, ""));
    }

    @Test
    void aRowWithSeveralRatesSaysSo() throws Exception {
        call(200, "POST", "/api/clients/billed", BILL.replace("01-31", "01-05"));
        profile("\"rate\":90,\"projectRates\":{\"Shop\":130}");
        String billing = read(BILLING);
        assertThat(ApiIntegrationTest.<List<Boolean>>value(billing, "$.rows[?(@.project == 'Shop')].uniformRate")).containsExactly(false);
        assertThat(ApiIntegrationTest.<List<Boolean>>value(billing, "$.rows[?(@.project == null)].uniformRate")).containsExactly(true);
        assertThat(ApiIntegrationTest.<Boolean>value(billing, "$.clients[0].uniformRate")).isFalse();
    }

    @Test
    void everyLayoutHasTheSameHoursAndAmounts() throws Exception {
        for (String rounding : List.of("0", "15")) {
            String day = read(STATEMENT + "&rounding=" + rounding);
            for (Map.Entry<String, Integer> layout : Map.of("day", 3, "project", 2, "line", 1).entrySet()) {
                String statement = read(STATEMENT + "&rounding=" + rounding + "&layout=" + layout.getKey());
                for (String sum : List.of("$.hours", "$.net", "$.tax", "$.gross")) assertThat(ApiIntegrationTest.<Object>value(statement, sum)).isEqualTo(value(day, sum));
                assertThat(ApiIntegrationTest.<Integer>value(statement, "$.invoiceLines.length()")).isEqualTo(layout.getValue());
                for (String[] sum : List.of(new String[]{"$.hours", "$.invoiceLines[*].hours"}, new String[]{"$.net", "$.invoiceLines[*].amount"})) {
                    double total = ApiIntegrationTest.<List<Double>>value(statement, sum[1]).stream().mapToDouble(Double::doubleValue).sum();
                    assertThat(total).isCloseTo(value(statement, sum[0]), org.assertj.core.data.Offset.offset(0.001));
                }
            }
        }
        String line = read(STATEMENT + "&layout=line");
        assertThat(ApiIntegrationTest.<Object>value(line, "$.invoiceLines[0].rate")).isNull();
        assertThat(ApiIntegrationTest.<String>value(line, "$.invoiceLines[0].text")).isEqualTo("2026-01-01 to 2026-01-31");
        assertThat(ApiIntegrationTest.<List<String>>value(read(STATEMENT + "&layout=project"), "$.invoiceLines[*].text")).containsExactly(null, "Shop");
        call(400, "GET", STATEMENT + "&layout=week", "");
    }

    @Test
    void itemsCountInTheStatementTheInvoiceAndTheTotals() throws Exception {
        String request = "{" + JANUARY + ",\"currency\":\"€\",\"taxPercent\":19,\"items\":%s}";
        String plain = read(STATEMENT);
        double timeNet = value(plain, "$.net");
        assertThat(timeNet).isEqualTo(269.7);
        assertThat(call(200, "POST", "/api/clients/statement", request.formatted("[]"))).isEqualTo(plain);
        String statement = call(200, "POST", "/api/clients/statement", request.formatted(ITEMS));
        assertThat(ApiIntegrationTest.<List<Double>>value(statement, "$.items[*].amount")).containsExactly(74.99, -20.0);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.timeNet")).isEqualTo(timeNet);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.itemsNet")).isEqualTo(54.99);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.net")).isEqualTo(324.69);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.tax")).isEqualTo(61.69);
        for (String wrong : List.of("[{\"text\":\"\",\"quantity\":1,\"price\":1}]", "[{\"text\":\"x\",\"quantity\":1.0001,\"price\":1}]",
            "[{\"text\":\"x\",\"quantity\":0,\"price\":1}]", "[{\"text\":\"x\",\"quantity\":1,\"price\":1e999999999}]", "[null]",
            "[" + "{\"text\":\"x\",\"quantity\":1,\"price\":1},".repeat(50) + "{\"text\":\"x\",\"quantity\":1,\"price\":1}]")) {
            call(400, "POST", "/api/clients/statement", request.formatted(wrong));
        }

        String items = ",\"layout\":\"line\",\"items\":" + ITEMS;
        call(409, "POST", "/api/invoices", invoice("1", "null", 269.7, 51.24, items));
        call(200, "POST", "/api/invoices", invoice("1", "null", 324.69, 61.69, items));
        String list = read(LIST);
        assertThat(ApiIntegrationTest.<Double>value(list, "$[0].gross")).isEqualTo(386.38);
        assertThat(ApiIntegrationTest.<List<Double>>value(list, "$[0].items[*].amount")).containsExactly(74.99, -20.0);
        String billing = read(BILLING);
        assertThat(ApiIntegrationTest.<Double>value(billing, "$.clients[0].invoice.gross")).isEqualTo(386.38);
        assertThat(ApiIntegrationTest.<Double>value(billing, "$.clients[0].amount")).isEqualTo(timeNet);
        assertThat(ApiIntegrationTest.<Double>value(billing, "$.totals[0].billedAmount")).isEqualTo(324.69);
        assertThat(ApiIntegrationTest.<Double>value(billing, "$.totals[0].openAmount")).isZero();

        profile("\"rate\":10,\"taxPercent\":7");
        String stored = read(STATEMENT + "&tax=0");
        for (String sum : List.of("$.items", "$.itemsNet", "$.timeNet", "$.net", "$.tax", "$.gross", "$.taxPercent")) {
            assertThat(ApiIntegrationTest.<Object>value(stored, sum)).as(sum).isEqualTo(value(statement, sum));
        }
        assertThat(ApiIntegrationTest.<List<Object>>value(read(STATEMENT + "&project=Shop"), "$.items")).isEmpty();
    }

    @Test
    void anOverrideWinsOverTheClientAndTheClientOverTheDefault() throws Exception {
        String defaults = read(STATEMENT + "&dueDays=14");
        assertThat(ApiIntegrationTest.<Integer>value(defaults, "$.taxPercent")).isEqualTo(19);
        assertThat(ApiIntegrationTest.<Integer>value(defaults, "$.dueDays")).isEqualTo(14);
        assertThat(ApiIntegrationTest.<String>value(defaults, "$.layout")).isEqualTo("day");
        profile("\"rate\":90,\"taxPercent\":7,\"dueDays\":0,\"invoiceNote\":\"PO 4821\",\"invoiceLayout\":\"project\"");
        String own = read(STATEMENT + "&dueDays=14");
        assertThat(ApiIntegrationTest.<Integer>value(own, "$.taxPercent")).isEqualTo(7);
        assertThat(ApiIntegrationTest.<Double>value(own, "$.tax")).isEqualTo(18.88);
        assertThat(ApiIntegrationTest.<Integer>value(own, "$.dueDays")).isZero();
        assertThat(ApiIntegrationTest.<String>value(own, "$.invoiceNote")).isEqualTo("PO 4821");
        assertThat(ApiIntegrationTest.<String>value(own, "$.layout")).isEqualTo("project");
        String override = read(STATEMENT + "&tax=0&layout=line");
        assertThat(ApiIntegrationTest.<Double>value(override, "$.tax")).isZero();
        assertThat(ApiIntegrationTest.<String>value(override, "$.layout")).isEqualTo("line");

        call(200, "POST", "/api/invoices", invoice("1", "null", 269.7, "0.00", "").replace("\"taxPercent\":19", "\"taxPercent\":0"));
        assertThat(ApiIntegrationTest.<Double>value(read(STATEMENT), "$.gross")).isEqualTo(269.7);
        for (String wrong : List.of("\"taxPercent\":101", "\"dueDays\":-1", "\"invoiceLayout\":\"week\"", "\"invoiceNote\":\"" + "x".repeat(1001) + "\"")) {
            call(400, "PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"archived\":false," + wrong + "}");
        }
    }

    @Test
    void anInvoiceFromBeforeKeepsItsAnswers() throws Exception {
        create("1", "\"2026-02-15\"");
        database.sql("UPDATE invoices SET net = 1000, tax = 70, tax_percent = NULL, made_period = DEFAULT").update();
        String list = read(LIST);
        assertThat(ApiIntegrationTest.<Double>value(list, "$[0].net")).isEqualTo(1000.0);
        assertThat(ApiIntegrationTest.<Double>value(list, "$[0].gross")).isEqualTo(1070.0);
        assertThat(ApiIntegrationTest.<List<Object>>value(list, "$[0].items")).isEmpty();
        profile("\"rate\":90,\"taxPercent\":19");
        String statement = read(STATEMENT);
        assertThat(ApiIntegrationTest.<Integer>value(statement, "$.taxPercent")).isEqualTo(7);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.net")).isEqualTo(1000.0);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.tax")).isEqualTo(70.0);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.gross")).isEqualTo(1070.0);
        assertThat(ApiIntegrationTest.<Double>value(read(BILLING), "$.clients[0].amount")).isEqualTo(269.7);
        assertThat(ApiIntegrationTest.<Double>value(read(BILLING), "$.totals[0].billedAmount")).isEqualTo(269.7);
        assertThat(read("/api/invoices/" + ApiIntegrationTest.<Integer>value(list, "$[0].id") + "/page")).isEqualTo("{\"page\":\"x\"}");
    }

    @Test
    void theOpenMonthsHaveTheNumbersOfTheOverview() throws Exception {
        add("API", "Globex", null, at("2025-11-03", 9, 0), at("2025-11-03", 12, 0));
        add("Old", "Acme", null, at("2025-12-03", 9, 0), at("2025-12-03", 12, 0));
        call(200, "POST", "/api/clients/entries", "{\"title\":\"Open\",\"from\":\"%s\",\"to\":\"%s\"}".formatted(at("2025-12-04", 9, 0), at("2025-12-04", 10, 0)));
        String months = "/api/clients/billing/months?today=2026-02-20&currency=€&count=";
        String open = read(months + 3);
        assertThat(ApiIntegrationTest.<List<String>>value(open, "$[*].month")).containsExactly("2026-01", "2025-12", "2025-11");
        for (int at = 0; at < 3; at++) {
            String overview = read("/api/clients/billing?currency=€&from=" + value(open, "$[" + at + "].from") + "&to=" + value(open, "$[" + at + "].to"));
            assertThat(ApiIntegrationTest.<List<Object>>value(open, "$[" + at + "].clients")).isEqualTo(value(overview, "$.clients[*].client"));
            assertThat(ApiIntegrationTest.<Integer>value(open, "$[" + at + "].unassignedSeconds")).isEqualTo(value(overview, "$.unassignedSeconds"));
            List<Double> amounts = ApiIntegrationTest.<List<Double>>value(overview, "$.totals[*].openAmount").stream().filter(amount -> amount > 0).toList();
            assertThat(ApiIntegrationTest.<List<Double>>value(open, "$[" + at + "].open[*].amount")).isEqualTo(amounts);
        }
        call(200, "POST", "/api/clients/billed", BILL);
        assertThat(ApiIntegrationTest.<List<String>>value(read(months + 3), "$[*].month")).containsExactly("2025-12", "2025-11");
        call(400, "GET", months + 25, "");
    }
}
