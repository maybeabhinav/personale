package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.Statement;
import com.abhinavgpt.server.dto.TimesheetRow;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.util.List;
import java.util.stream.LongStream;

import static org.assertj.core.api.Assertions.assertThat;

class StatementMathTest {

    @Test
    void theTaxOfAnOldInvoiceGivesItsPercentage() {
        for (String[] sums : new String[][]{{"4321.09", "821.01", "19"}, {"1000", "70", "7"}, {"200", "15.40", "7.7"}, {"0.00", "0.00", "0"}, {"10", "0", "0"}}) {
            assertThat(StatementMath.percentOf(new BigDecimal(sums[0]), new BigDecimal(sums[1]))).isEqualTo(new BigDecimal(sums[2]));
        }
    }

    private static List<Statement.Line> lines(int rounding, String rate, long... seconds) {
        List<TimesheetRow> rows = LongStream.of(seconds).mapToObj(value -> new TimesheetRow("2026-11-02", null, value, List.of(), null, true)).toList();
        return StatementMath.lines(rows, rounding, project -> new BigDecimal(rate));
    }

    private static List<String> hours(int rounding, long... seconds) {
        return lines(rounding, "0", seconds).stream().map(line -> line.hours().toPlainString()).toList();
    }

    private static String amount(int rounding, String rate, long seconds) {
        return lines(rounding, rate, seconds).getFirst().amount().toPlainString();
    }

    @Test
    void withoutRoundingTheLinesAddUpToTheRoundedTotal() {
        assertThat(hours(0, 1200, 1200, 1200)).containsExactly("0.33", "0.34", "0.33");
        assertThat(StatementMath.sum(lines(0, "0", 1200, 1200, 1200), Statement.Line::hours)).isEqualByComparingTo("1.00");
        assertThat(hours(0, 17, 1, 18)).containsExactly("0.00", "0.01", "0.00");
    }

    @Test
    void aStartedStepCountsAsAWholeStep() {
        assertThat(hours(15, 1, 899, 900, 901, 0)).containsExactly("0.25", "0.25", "0.25", "0.50", "0.00");
        assertThat(hours(5, 301, 1500)).containsExactly("0.17", "0.42");
    }

    @Test
    void halfACentRoundsUp() {
        assertThat(amount(15, "0.10", 900)).isEqualTo("0.03");
        assertThat(amount(15, "100.50", 900)).isEqualTo("25.13");
        assertThat(amount(6, "10.05", 360)).isEqualTo("1.01");
        assertThat(StatementMath.tax(new BigDecimal("4882.50"), new BigDecimal("19"))).isEqualTo("927.68");
        assertThat(StatementMath.tax(new BigDecimal("0.50"), new BigDecimal("19"))).isEqualTo("0.10");
        assertThat(StatementMath.tax(new BigDecimal("100.00"), new BigDecimal("8.125"))).isEqualTo("8.13");
    }
}
