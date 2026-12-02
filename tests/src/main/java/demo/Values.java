package demo;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.Arrays;
import java.util.Date;

/** Value types that COM clients have their own types for: dates, decimals, bytes, tables. */
public class Values {

    // --- dates (COM Date)
    public static LocalDate nextDay(LocalDate d) { return d.plusDays(1); }
    public static LocalDateTime plusHours(LocalDateTime t, int h) { return t.plusHours(h); }
    public static Date sameDate(Date d) { return d; }
    public static Instant sameInstant(Instant i) { return i; }
    public static LocalDateTime at(int y, int mo, int d, int h, int mi, int s) {
        return LocalDateTime.of(y, mo, d, h, mi, s);
    }

    // --- decimals (COM Decimal, Currency)
    public static BigDecimal add(BigDecimal a, BigDecimal b) { return a.add(b); }
    public static BigDecimal big() { return new BigDecimal("12345678901234567890.123456789"); }
    public static BigDecimal huge() { return new BigDecimal("1E+40"); }
    public static double half(double d) { return d / 2; }

    // --- bytes (COM Byte arrays): 0, 50, 100, 150, 200, ... (as unsigned)
    public static byte[] bytes(int n) {
        byte[] b = new byte[n];
        for (int i = 0; i < n; i++) b[i] = (byte) (i * 50);
        return b;
    }
    public static int sum(byte[] b) {
        int s = 0;
        for (byte x : b) s += x & 0xFF;
        return s;
    }

    // --- tables (2-dimensional arrays, e.g. an Excel range)
    public static String[][] table() { return new String[][] {{"a", "b"}, {"c", "d"}}; }
    public static int[][] jagged() { return new int[][] {{1}, {2, 3}}; }
    public static String join(String[][] t) {
        StringBuilder sb = new StringBuilder();
        for (String[] row : t) sb.append(sb.length() == 0 ? "" : ";").append(String.join(",", row));
        return sb.toString();
    }
    public static double total(double[][] t) {
        return Arrays.stream(t).flatMapToDouble(Arrays::stream).sum();
    }

    /** The Java class and value of whatever arrives: shows what a COM value became. */
    public static String describe(Object o) {
        if (o == null) return "null";
        String v = o instanceof BigDecimal b ? b.toPlainString() : String.valueOf(o);
        return o.getClass().getSimpleName() + ":" + v;
    }
}
