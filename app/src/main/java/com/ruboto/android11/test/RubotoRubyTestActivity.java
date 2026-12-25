package com.ruboto.android11.test;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.view.View;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.DashboardSummary;
import com.ruboto.android11.test.databinding.ActivityMainBinding;
import com.ruboto.android11.test.ui.QuickAddDialogs;

/**
 * Pure Java native Android home screen for بقالة العزي للمواد الغذائية.
 * Preserves the exact class name and applicationId for seamless in-place upgrades.
 */
public class RubotoRubyTestActivity extends Activity {

    private ActivityMainBinding binding;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        long createStart = AppMetrics.monotonicMs();
        AppMetrics.markAppStartIfUnset();
        super.onCreate(savedInstanceState);
        try {
            binding = ActivityMainBinding.inflate(getLayoutInflater());
            setContentView(binding.getRoot());
            bindClickListeners();
            AppMetrics.markFirstScreenReady(Math.max(0.0, AppMetrics.monotonicMs() - createStart));
            refreshDashboardAsync(true);
        } catch (Throwable e) {
            AppMetrics.recordError("RubotoRubyTestActivity.onCreate", e);
            UiUtils.renderErrorScreen(this, "تعذر تشغيل الشاشة الرئيسية", e);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (binding != null) {
            refreshDashboardAsync(false);
        }
    }

    private void bindClickListeners() {
        bindSectionCard(binding.cardInvoices, "invoices");
        bindSectionCard(binding.cardItems, "items");
        bindSectionCard(binding.cardCustomers, "customers");
        bindSectionCard(binding.cardSuppliers, "suppliers");
        bindSectionCard(binding.cardAccounts, "accounts");
        bindSectionCard(binding.cardReports, "reports");
        bindSectionCard(binding.cardLog, "operations_log");
        bindSectionCard(binding.cardBackup, "backup");

        binding.cardSettings.setOnClickListener(v ->
                startActivity(new Intent(this, SettingsActivity.class)));

        binding.btnDiagnostics.setOnClickListener(v ->
                startActivity(new Intent(this, DiagnosticsActivity.class)));

        binding.btnQuickAdd.setOnClickListener(v ->
                QuickAddDialogs.showQuickAddMenu(this, () -> refreshDashboardAsync(false)));
    }

    private void bindSectionCard(View card, String sectionKey) {
        card.setOnClickListener(v -> {
            Intent intent = new Intent(this, SectionStatusActivity.class);
            intent.putExtra(SectionStatusActivity.EXTRA_SECTION_KEY, sectionKey);
            startActivity(intent);
        });
    }

    private void refreshDashboardAsync(boolean ensureInitialized) {
        UiUtils.runInBackground(() -> {
            try {
                DatabaseManager db = DatabaseManager.getInstance(this);
                if (ensureInitialized || db.getLastIntegrity() == null) {
                    db.initializeAndVerify();
                }
                String storeName = db.getSetting("store_name", "بقالة العزي للمواد الغذائية");
                DashboardSummary summary = db.dashboardSummary();
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.tvStoreTitle.setText(storeName);
                        binding.tvStatInvoices.setText(String.valueOf(summary.invoices));
                        binding.tvStatItems.setText(String.valueOf(summary.items));
                        binding.tvStatCustomers.setText(String.valueOf(summary.customers));
                    }
                });
            } catch (Throwable e) {
                AppMetrics.recordError("RubotoRubyTestActivity.refresh", e);
            }
        });
    }
}
