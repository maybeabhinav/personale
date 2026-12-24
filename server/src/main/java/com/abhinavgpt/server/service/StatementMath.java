package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.InvoiceItem;
import com.abhinavgpt.server.dto.Statement;
import com.abhinavgpt.server.dto.TimesheetRow;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;
import java.util.stream.Collectors;
import java.util.stream.IntStream;

/** The only place that turns recorded seconds into hours and money. */
final class StatementMath {

    private static final BigDecimal SECONDS_PER_HOUR = BigDecimal.valueOf(3600);

    private static final int MAX_SCALE = 30;

    private record GroupKey(String text, String currency) {}

    private StatementMath() {}

    /** Without rounding each line takes the rest of a running total, so the lines add up to the rounded total. */
    static List<Statement.Line> lines(List<TimesheetRow> rows, int rounding, Function<String, BigDecimal> rateOf) {
        List<Statement.Line> lines = new ArrayList<>();
        long before = 0;
        BigDecimal shown = BigDecimal.ZERO;
        for (TimesheetRow row : rows) {
            before += row.seconds();
            BigDecimal hours = rounding > 0 ? hours(roundedUp(row.seconds(), rounding * 60L)) : hours(before).subtract(shown);
            shown = shown.add(hours);
            BigDecimal rate = rateOf.apply(row.project());
            lines.add(new Statement.Line(row.date(), row.project(), row.seconds(), hours, rate, money(hours.multiply(rate)),
                row.descriptions(), row.note(), row.raw(), null));
        }
        return lines;
    }

    /** The lines of an invoice are sums of day lines, so each layout has the same hours and the same amount. */
    static List<Statement.InvoiceLine> invoiceLines(List<Statement.Line> lines, String layout, String period) {
        if ("day".equals(layout)) return lines.stream().map(line -> grouped(line.date(), List.of(line))).toList();
        boolean perProject = "project".equals(layout);
        Map<GroupKey, List<Statement.Line>> groups = lines.stream()
            .sorted(Comparator.comparing(line -> perProject ? Objects.requireNonNullElse(line.project(), "") : ""))
            .collect(Collectors.groupingBy(line -> new GroupKey(perProject ? line.project() : period, line.currency()), LinkedHashMap::new, Collectors.toList()));
        return groups.entrySet().stream().map(group -> grouped(group.getKey().text(), group.getValue())).toList();
    }

    private static Statement.InvoiceLine grouped(String text, List<Statement.Line> lines) {
        BigDecimal rate = lines.getFirst().rate();
        return new Statement.InvoiceLine(text, sum(lines, Statement.Line::hours), lines.stream().allMatch(line -> line.rate().equals(rate)) ? rate : null,
            sum(lines, Statement.Line::amount), lines.getFirst().currency());
    }

    static InvoiceItem priced(InvoiceItem item) {
        return new InvoiceItem(item.text().strip(), item.quantity(), item.price(), money(item.quantity().multiply(item.price())));
    }

    /** False for a negative, too large or too exact number. Rounding a number with a huge exponent would build all its digits. */
    static boolean isNumber(BigDecimal number, long max) {
        return number.signum() >= 0 && number.scale() >= -MAX_SCALE && number.scale() <= MAX_SCALE && number.compareTo(BigDecimal.valueOf(max)) <= 0;
    }

    static BigDecimal tax(BigDecimal net, BigDecimal percent) {
        return money(net.multiply(percent).movePointLeft(2));
    }

    /** The shortest percentage that gives this tax, for an invoice that did not keep its own. */
    static BigDecimal percentOf(BigDecimal net, BigDecimal tax) {
        if (net.signum() == 0) return BigDecimal.ZERO;
        BigDecimal exact = tax.movePointRight(2).divide(net, MAX_SCALE, RoundingMode.HALF_UP);
        return IntStream.rangeClosed(0, 2).mapToObj(scale -> exact.setScale(scale, RoundingMode.HALF_UP))
            .filter(percent -> tax(net, percent).compareTo(tax) == 0).findFirst().orElse(money(exact));
    }

    static BigDecimal money(BigDecimal amount) {
        return amount.setScale(2, RoundingMode.HALF_UP);
    }

    static <T> BigDecimal sum(List<T> parts, Function<T, BigDecimal> amount) {
        return parts.stream().map(amount).reduce(BigDecimal.ZERO.setScale(2), BigDecimal::add);
    }

    private static long roundedUp(long seconds, long step) {
        return Math.ceilDiv(seconds, step) * step;
    }

    private static BigDecimal hours(long seconds) {
        return BigDecimal.valueOf(seconds).divide(SECONDS_PER_HOUR, 2, RoundingMode.HALF_UP);
    }
}
