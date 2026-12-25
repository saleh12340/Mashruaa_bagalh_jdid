package com.ruboto.android11.test;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.RuntimeSelfCheck;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.IntegrityReport;
import com.ruboto.android11.test.databinding.ActivityDiagnosticsBinding;

import java.util.Map;

/**
 * Pure Java internal diagnostics screen displaying runtime health,
 * SQLite integrity, table counts, self-check results, and latency metrics.
 */
public class DiagnosticsActivity extends Activity {

    private ActivityDiagnosticsBinding binding;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try {
            binding = ActivityDiagnosticsBinding.inflate(getLayoutInflater());
            setContentView(binding.getRoot());

            binding.btnBack.setOnClickListener(v -> finish());
            binding.btnRecheck.setOnClickListener(v -> runDiagnosticsAsync());
            binding.btnOpenSavedRecords.setOnClickListener(v ->
                    startActivity(new Intent(this, SavedRecordsActivity.class)));

            runDiagnosticsAsync();
        } catch (Throwable e) {
            AppMetrics.recordError("DiagnosticsActivity.onCreate", e);
            UiUtils.renderErrorScreen(this, "تعذر فتح شاشة التشخيص", e);
        }
    }

    private void runDiagnosticsAsync() {
        binding.btnRecheck.setEnabled(false);
        UiUtils.runInBackground(() -> {
            try {
                DatabaseManager db = DatabaseManager.getInstance(this);
                IntegrityReport report = db.integrityCheck();
                Map<String, Integer> counts = db.tableCounts();
                int legacyCount = counts.containsKey(DatabaseManager.TABLE_TEST_ENTRIES)
                        ? counts.get(DatabaseManager.TABLE_TEST_ENTRIES)
                        : 0;
                RuntimeSelfCheck.Report probe = RuntimeSelfCheck.runAll(legacyCount);
                AppMetrics.Snapshot snap = AppMetrics.snapshot();

                String runtimeText = "• اللغة الأساسية: Java 17 (Android أصلي 100%)\n"
                        + "• البيئة: " + RuntimeSelfCheck.javaRuntimeSummary() + "\n"
                        + "• الجهاز: " + RuntimeSelfCheck.androidEnvironmentSummary() + "\n"
                        + "• بيئة التشغيل: Android أصلي فقط بدون محرك ويب أو مفسر خارجي\n"
                        + "• زمن فتح أول شاشة: " + AppMetrics.formatMs(snap.firstScreenMs) + "\n"
                        + "• زمن تهيئة SQLite: " + AppMetrics.formatMs(snap.dbInitMs);

                StringBuilder sqliteText = new StringBuilder();
                sqliteText.append("• الملف: ").append(DatabaseManager.DB_NAME).append('\n');
                sqliteText.append("• إصدار المخطط: ").append(report.schemaVersion)
                        .append(" (المطلوب ").append(DatabaseManager.DB_SCHEMA_VERSION).append(")\n");
                sqliteText.append("• فحص quick_check: ").append(report.quickCheck).append('\n');
                sqliteText.append("• القيود المرجعية FK: ").append(report.foreignKeysEnabled ? "مفعّلة" : "معطّلة").append('\n');
                sqliteText.append("• آخر قراءة: ").append(AppMetrics.formatMs(snap.lastReadMs))
                        .append(" | آخر كتابة: ").append(AppMetrics.formatMs(snap.lastWriteMs)).append('\n');
                sqliteText.append("• عدد الجداول المطلوبة: ").append(DatabaseManager.REQUIRED_TABLES.size())
                        .append(" (مفقود: ").append(report.missingTables.size()).append(")\n\n");
                for (Map.Entry<String, Integer> e : counts.entrySet()) {
                    sqliteText.append("  - ").append(e.getKey()).append(": ").append(e.getValue()).append('\n');
                }

                StringBuilder probeText = new StringBuilder();
                probeText.append("النتيجة: ").append(probe.passed).append(" / ").append(probe.total)
                        .append(" ناجح (").append(AppMetrics.formatMs(probe.elapsedMs)).append(")\n");
                for (RuntimeSelfCheck.Check check : probe.checks) {
                    probeText.append(check.passed ? "✓ " : "✗ ")
                            .append(check.label).append(": ").append(check.detail).append('\n');
                }

                String errorsText = "• آخر عملية ناجحة: "
                        + (snap.lastSuccess == null ? "لا يوجد بعد" : snap.lastSuccess) + "\n"
                        + "• آخر خطأ: "
                        + (snap.lastError == null ? "لا توجد أخطاء مسجلة" : snap.lastError);

                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.tvRuntimeInfo.setText(runtimeText);
                        binding.tvSqliteInfo.setText(sqliteText.toString().trim());
                        binding.tvProbeInfo.setText(probeText.toString().trim());
                        binding.tvErrorsInfo.setText(errorsText);
                        binding.btnRecheck.setEnabled(true);
                    }
                });
            } catch (Throwable e) {
                AppMetrics.recordError("DiagnosticsActivity.run", e);
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.btnRecheck.setEnabled(true);
                        UiUtils.showErrorDialog(this, "تعذر إكمال الفحص", e);
                    }
                });
            }
        });
    }
}
