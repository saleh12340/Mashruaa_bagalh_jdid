package com.ruboto.android11.test;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.LinearLayoutManager;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.CustomerRecord;
import com.ruboto.android11.test.data.Models.DisplayRow;
import com.ruboto.android11.test.data.Models.ExpenseRecord;
import com.ruboto.android11.test.data.Models.ItemRecord;
import com.ruboto.android11.test.data.Models.SectionInfo;
import com.ruboto.android11.test.data.Models.SupplierRecord;
import com.ruboto.android11.test.data.Models.TableStat;
import com.ruboto.android11.test.databinding.ActivitySectionStatusBinding;
import com.ruboto.android11.test.ui.QuickAddDialogs;
import com.ruboto.android11.test.ui.RecordsAdapter;

import java.util.ArrayList;
import java.util.List;

/**
 * Pure Java section overview and live CRUD list screen backed by RecyclerView + SQLite.
 */
public class SectionStatusActivity extends Activity {

    public static final String EXTRA_SECTION_KEY = "section_key";
    private static final String STATE_SECTION_KEY = "state_section_key";

    private ActivitySectionStatusBinding binding;
    private RecordsAdapter adapter;
    private String sectionKey = "items";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (savedInstanceState != null) {
            sectionKey = savedInstanceState.getString(STATE_SECTION_KEY, "items");
        } else {
            String extra = getIntent() != null ? getIntent().getStringExtra(EXTRA_SECTION_KEY) : null;
            sectionKey = (extra == null || extra.trim().isEmpty()) ? "items" : extra.trim();
        }

        try {
            binding = ActivitySectionStatusBinding.inflate(getLayoutInflater());
            setContentView(binding.getRoot());

            adapter = new RecordsAdapter(this::onRecordClicked);
            binding.rvRecords.setLayoutManager(new LinearLayoutManager(this));
            binding.rvRecords.setAdapter(adapter);

            binding.btnBackHome.setOnClickListener(v -> finish());
            binding.btnAddInSection.setOnClickListener(v -> openAddDialogForSection());

            boolean supportsRecords = supportsQuickAdd(sectionKey);
            binding.cardRecordsContainer.setVisibility(supportsRecords ? View.VISIBLE : View.GONE);

            loadSectionAsync();
        } catch (Throwable e) {
            AppMetrics.recordError("SectionStatusActivity.onCreate", e);
            UiUtils.renderErrorScreen(this, "تعذر فتح القسم", e);
        }
    }

    @Override
    protected void onSaveInstanceState(@NonNull Bundle outState) {
        super.onSaveInstanceState(outState);
        outState.putString(STATE_SECTION_KEY, sectionKey);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (binding != null) {
            loadSectionAsync();
        }
    }

    private boolean supportsQuickAdd(String key) {
        return "items".equals(key)
                || "customers".equals(key)
                || "suppliers".equals(key)
                || "accounts".equals(key);
    }

    private void openAddDialogForSection() {
        Runnable reload = this::loadSectionAsync;
        switch (sectionKey) {
            case "items":
                QuickAddDialogs.showItemDialog(this, null, reload);
                break;
            case "customers":
                QuickAddDialogs.showCustomerDialog(this, null, reload);
                break;
            case "suppliers":
                QuickAddDialogs.showSupplierDialog(this, null, reload);
                break;
            case "accounts":
                QuickAddDialogs.showExpenseDialog(this, null, reload);
                break;
            default:
                break;
        }
    }

    private void onRecordClicked(DisplayRow row) {
        Runnable reload = this::loadSectionAsync;
        if ("item".equals(row.kind) && row.payload instanceof ItemRecord) {
            QuickAddDialogs.showItemDialog(this, (ItemRecord) row.payload, reload);
        } else if ("customer".equals(row.kind) && row.payload instanceof CustomerRecord) {
            QuickAddDialogs.showCustomerDialog(this, (CustomerRecord) row.payload, reload);
        } else if ("supplier".equals(row.kind) && row.payload instanceof SupplierRecord) {
            QuickAddDialogs.showSupplierDialog(this, (SupplierRecord) row.payload, reload);
        } else if ("expense".equals(row.kind) && row.payload instanceof ExpenseRecord) {
            QuickAddDialogs.showExpenseDialog(this, (ExpenseRecord) row.payload, reload);
        }
    }

    private void loadSectionAsync() {
        UiUtils.runInBackground(() -> {
            try {
                DatabaseManager db = DatabaseManager.getInstance(this);
                SectionInfo info = db.sectionStatus(sectionKey);
                String currency = db.getSetting("currency_symbol", "ر.ي");
                List<DisplayRow> displayRows = buildDisplayRows(db, sectionKey, currency);

                StringBuilder tablesText = new StringBuilder();
                for (int i = 0; i < info.tables.size(); i++) {
                    TableStat stat = info.tables.get(i);
                    if (i > 0) {
                        tablesText.append('\n');
                    }
                    tablesText.append("• ").append(stat.label)
                            .append(" (").append(stat.name).append("): ")
                            .append(stat.count);
                }

                String finalTables = tablesText.toString();
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.tvSectionTitle.setText(info.title);
                        binding.tvSectionSubtitle.setText(info.subtitle);
                        binding.tvSectionBadge.setText(info.phase);
                        binding.tvSectionTables.setText(finalTables);

                        if (supportsQuickAdd(sectionKey)) {
                            adapter.submitList(displayRows);
                            boolean empty = displayRows.isEmpty();
                            binding.tvEmptyRecords.setVisibility(empty ? View.VISIBLE : View.GONE);
                            binding.rvRecords.setVisibility(empty ? View.GONE : View.VISIBLE);
                        }
                    }
                });
            } catch (Throwable e) {
                AppMetrics.recordError("SectionStatusActivity.load", e);
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this)) {
                        UiUtils.showErrorDialog(this, "تعذر تحميل بيانات القسم", e);
                    }
                });
            }
        });
    }

    private List<DisplayRow> buildDisplayRows(DatabaseManager db, String key, String currency) {
        List<DisplayRow> rows = new ArrayList<>();
        switch (key) {
            case "items":
                for (ItemRecord item : db.recentItems(200)) {
                    rows.add(new DisplayRow(
                            item.id,
                            item.name,
                            "الوحدة: " + item.unit + " • الكمية: " + item.stockQty,
                            UiUtils.formatMoney(item.salePrice, currency),
                            "item",
                            item
                    ));
                }
                break;
            case "customers":
                for (CustomerRecord customer : db.recentCustomers(200)) {
                    String phoneText = customer.phone.isEmpty() ? "بدون رقم هاتف" : "هاتف: " + customer.phone;
                    rows.add(new DisplayRow(
                            customer.id,
                            customer.name,
                            phoneText,
                            UiUtils.formatMoney(customer.currentBalance, currency),
                            "customer",
                            customer
                    ));
                }
                break;
            case "suppliers":
                for (SupplierRecord supplier : db.recentSuppliers(200)) {
                    String phoneText = supplier.phone.isEmpty() ? "بدون رقم هاتف" : "هاتف: " + supplier.phone;
                    rows.add(new DisplayRow(
                            supplier.id,
                            supplier.name,
                            phoneText,
                            UiUtils.formatMoney(supplier.currentBalance, currency),
                            "supplier",
                            supplier
                    ));
                }
                break;
            case "accounts":
                for (ExpenseRecord expense : db.recentExpenses(200)) {
                    String sub = expense.description.isEmpty()
                            ? "التاريخ: " + expense.expenseDate
                            : expense.description + " • " + expense.expenseDate;
                    rows.add(new DisplayRow(
                            expense.id,
                            expense.category,
                            sub,
                            UiUtils.formatMoney(expense.amount, currency),
                            "expense",
                            expense
                    ));
                }
                break;
            default:
                break;
        }
        return rows;
    }
}
