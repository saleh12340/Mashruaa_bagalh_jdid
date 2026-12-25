package com.ruboto.android11.test;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.RuntimeSelfCheck;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;

import org.junit.Test;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.List;
import java.util.stream.Collectors;
import java.util.stream.Stream;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

/**
 * Pure JVM unit tests verifying Java 17 conversion integrity, BigDecimal math,
 * Arabic UTF-8 handling, schema preservation constants, and absence of Ruby/Kotlin/WebView.
 */
public class AppCoreUnitTest {

    @Test
    public void preservesIdentityAndDatabaseSchemaConstants() {
        assertEquals("com.ruboto.android11.test", BuildConfig.APPLICATION_ID);
        assertEquals("ruboto_android11_test.db", DatabaseManager.DB_NAME);
        assertEquals(2, DatabaseManager.DB_SCHEMA_VERSION);
        assertEquals(11, DatabaseManager.REQUIRED_TABLES.size());
        assertEquals(8, DatabaseManager.SUPPORTED_UNITS.size());
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("test_entries"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("items"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("customers"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("suppliers"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("invoices"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("invoice_items"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("transactions"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("payments"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("expenses"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("settings"));
        assertTrue(DatabaseManager.REQUIRED_TABLES.contains("database_version"));
        assertEquals("بقالة العزي للمواد الغذائية", DatabaseManager.DEFAULT_SETTINGS.get("store_name"));
        assertEquals("ر.ي", DatabaseManager.DEFAULT_SETTINGS.get("currency_symbol"));
        assertEquals("80mm", DatabaseManager.DEFAULT_SETTINGS.get("printer_paper_width"));
        assertEquals("1", DatabaseManager.DEFAULT_SETTINGS.get("free_invoice_deduct_stock"));
    }

    @Test
    public void convertsArabicDigitsAndFormatsBigDecimalAccurately() {
        assertEquals("12345.67", UiUtils.englishDigits("١٢٣٤٥.٦٧"));
        assertEquals("9876", UiUtils.englishDigits("۹۸۷۶"));
        assertEquals("1500.50", UiUtils.normalizeDecimalStr("١٥٠٠.٥", 2, "السعر", true));
        assertEquals("2.5", UiUtils.normalizeDecimalStr("٢.٥٠٠", 3, "الكمية", true));
        assertEquals("3", UiUtils.normalizeDecimalStr("3.000", 3, "الكمية", true));
        assertEquals("999999999999.13", UiUtils.formatDecimal("999999999999.125", 2));
        assertEquals("125.00 ر.ي", UiUtils.formatMoney("١٢٥", "ر.ي"));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsNegativeDecimalValue() {
        UiUtils.normalizeDecimalStr("-5", 2, "المبلغ", true);
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsZeroWhenDisallowed() {
        UiUtils.normalizeDecimalStr("0", 2, "المبلغ", false);
    }

    @Test
    public void tracksAppMetricsAndSelfChecks() {
        AppMetrics.resetForTest();
        AppMetrics.markAppStartIfUnset();
        AppMetrics.markFirstScreenReady(18.4);
        AppMetrics.recordDbInit(12.2, true);
        AppMetrics.recordSqliteRead(1.3);
        AppMetrics.recordSqliteWrite(2.8);
        AppMetrics.recordSuccess("ok");

        AppMetrics.Snapshot snap = AppMetrics.snapshot();
        assertTrue(snap.dbReady);
        assertEquals("18.4 ms", AppMetrics.formatMs(snap.firstScreenMs));
        assertEquals("12.2 ms", AppMetrics.formatMs(snap.dbInitMs));
        assertEquals("ok", snap.lastSuccess);
        assertNull(snap.lastError);

        RuntimeSelfCheck.Report report = RuntimeSelfCheck.runAll(0);
        assertEquals(report.total, report.passed);
        assertNotNull(report.checks);
        assertFalse(report.checks.isEmpty());
    }

    @Test
    public void containsZeroRubyRubotoJRubyKotlinOrWebUiSources() throws IOException {
        Path appSrc = Paths.get("src", "main");
        if (!Files.exists(appSrc)) {
            appSrc = Paths.get("app", "src", "main");
        }
        assertTrue("Expected app/src/main to exist", Files.exists(appSrc));

        try (Stream<Path> walk = Files.walk(appSrc)) {
            List<Path> files = walk.filter(Files::isRegularFile).collect(Collectors.toList());
            for (Path file : files) {
                String name = file.getFileName().toString().toLowerCase();
                assertFalse("Forbidden Ruby file: " + file, name.endsWith(".rb"));
                assertFalse("Forbidden Kotlin file: " + file, name.endsWith(".kt") || name.endsWith(".kts"));
                assertFalse("Forbidden web asset: " + file,
                        name.endsWith(".html") || name.endsWith(".css") || name.endsWith(".js"));
                String pathStr = file.toString().replace('\\', '/');
                assertFalse("Forbidden org/ruboto path: " + file, pathStr.contains("/org/ruboto/"));

                if (name.endsWith(".java") || name.endsWith(".xml")) {
                    String content = new String(Files.readAllBytes(file), StandardCharsets.UTF_8);
                    assertFalse("Forbidden org.ruboto reference in " + file, content.contains("org.ruboto."));
                    assertFalse("Forbidden org.jruby reference in " + file, content.contains("org.jruby."));
                    assertFalse("Forbidden WebView reference in " + file, content.contains("WebView"));
                }
            }
        }
    }
}
