package com.ruboto.android11.test.core;

import android.os.Build;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * Pure Java 17 self-checks replacing ruby_runtime_probe.rb.
 */
public final class RuntimeSelfCheck {

    private RuntimeSelfCheck() {
    }

    public static Report runAll(int legacyEntryCount) {
        long start = AppMetrics.monotonicMs();
        List<Check> checks = new ArrayList<>();

        checks.add(checkBigDecimal());
        checks.add(checkArabicUtf8());
        checks.add(checkDigitNormalization());
        checks.add(checkSqliteCount(legacyEntryCount));

        int passed = 0;
        for (Check c : checks) {
            if (c.passed) {
                passed++;
            }
        }
        double elapsed = Math.max(0.0, AppMetrics.monotonicMs() - start);
        return new Report(passed, checks.size(), elapsed, Collections.unmodifiableList(checks));
    }

    public static String androidEnvironmentSummary() {
        String manufacturer = Build.MANUFACTURER != null ? Build.MANUFACTURER : "Unknown";
        String model = Build.MODEL != null ? Build.MODEL : "Device";
        String release = Build.VERSION.RELEASE != null ? Build.VERSION.RELEASE : "?";
        int sdk = Build.VERSION.SDK_INT;
        return manufacturer + " " + model + " • Android " + release + " (API " + sdk + ")";
    }

    public static String javaRuntimeSummary() {
        String version = System.getProperty("java.version", "17");
        String vmName = System.getProperty("java.vm.name", "ART");
        return "Java " + version + " • " + vmName;
    }

    private static Check checkBigDecimal() {
        BigDecimal sum = new BigDecimal("0.10").add(new BigDecimal("0.20"));
        boolean ok = "0.30".equals(sum.toPlainString())
                && "999999999999.13".equals(UiUtils.formatDecimal("999999999999.125", 2));
        return new Check("دقة BigDecimal المالية", ok, ok ? "0.10 + 0.20 = 0.30" : "نتيجة غير مطابقة");
    }

    private static Check checkArabicUtf8() {
        String sample = "بقالة العزي للمواد الغذائية";
        boolean ok = sample.length() == 27 && sample.contains("العزي");
        return new Check("معالجة النصوص العربية UTF-8", ok, ok ? sample : "فشل UTF-8");
    }

    private static Check checkDigitNormalization() {
        String converted = UiUtils.englishDigits("١٢٣٤٥.٦٧");
        boolean ok = "12345.67".equals(converted);
        return new Check("توحيد الأرقام الإنجليزية", ok, ok ? "١٢٣٤٥.٦٧ → " + converted : converted);
    }

    private static Check checkSqliteCount(int count) {
        boolean ok = count >= 0;
        return new Check("قراءة جدول SQLite", ok, String.format(Locale.US, "test_entries = %d", count));
    }

    public static final class Check {
        public final String label;
        public final boolean passed;
        public final String detail;

        public Check(String label, boolean passed, String detail) {
            this.label = label;
            this.passed = passed;
            this.detail = detail;
        }
    }

    public static final class Report {
        public final int passed;
        public final int total;
        public final double elapsedMs;
        public final List<Check> checks;

        public Report(int passed, int total, double elapsedMs, List<Check> checks) {
            this.passed = passed;
            this.total = total;
            this.elapsedMs = elapsedMs;
            this.checks = checks;
        }
    }
}
