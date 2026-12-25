package com.ruboto.android11.test.ui;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.view.LayoutInflater;
import android.widget.Button;
import android.widget.Toast;

import com.ruboto.android11.test.SettingsActivity;
import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.CustomerRecord;
import com.ruboto.android11.test.data.Models.ExpenseRecord;
import com.ruboto.android11.test.data.Models.ItemRecord;
import com.ruboto.android11.test.data.Models.SupplierRecord;
import com.ruboto.android11.test.databinding.DialogEntryFormBinding;
import com.ruboto.android11.test.databinding.DialogExpenseFormBinding;
import com.ruboto.android11.test.databinding.DialogItemFormBinding;
import com.ruboto.android11.test.databinding.DialogPartyFormBinding;

import java.util.List;

/**
 * Reusable native AlertDialog forms for fast create/edit/delete operations
 * executed safely off the main thread against SQLite.
 */
public final class QuickAddDialogs {

    private QuickAddDialogs() {
    }

    public static void showQuickAddMenu(Activity activity, Runnable onChanged) {
        if (!UiUtils.isActivityAlive(activity)) {
            return;
        }
        String[] options = {
                "إضافة صنف جديد",
                "إضافة عميل جديد",
                "إضافة مورد جديد",
                "إضافة مصروف يومي",
                "فتح إعدادات البقالة"
        };
        new AlertDialog.Builder(activity)
                .setTitle("إضافة سريعة")
                .setItems(options, (dialog, which) -> {
                    switch (which) {
                        case 0:
                            showItemDialog(activity, null, onChanged);
                            break;
                        case 1:
                            showCustomerDialog(activity, null, onChanged);
                            break;
                        case 2:
                            showSupplierDialog(activity, null, onChanged);
                            break;
                        case 3:
                            showExpenseDialog(activity, null, onChanged);
                            break;
                        case 4:
                            activity.startActivity(new Intent(activity, SettingsActivity.class));
                            break;
                        default:
                            break;
                    }
                })
                .setNegativeButton("إلغاء", null)
                .show();
    }

    public static void showItemDialog(Activity activity, ItemRecord existing, Runnable onChanged) {
        if (!UiUtils.isActivityAlive(activity)) {
            return;
        }
        DialogItemFormBinding form = DialogItemFormBinding.inflate(LayoutInflater.from(activity));
        List<String> units = DatabaseManager.SUPPORTED_UNITS;
        final String[] selectedUnit = {existing != null && units.contains(existing.unit) ? existing.unit : units.get(0)};

        if (existing != null) {
            form.etItemName.setText(existing.name);
            form.etItemPrice.setText(existing.salePrice);
            form.etItemQty.setText(existing.stockQty);
        }
        form.btnPickUnit.setText(selectedUnit[0]);
        form.btnPickUnit.setOnClickListener(v -> {
            String[] unitArray = units.toArray(new String[0]);
            int checked = Math.max(0, units.indexOf(selectedUnit[0]));
            new AlertDialog.Builder(activity)
                    .setTitle("اختر الوحدة")
                    .setSingleChoiceItems(unitArray, checked, (d, idx) -> {
                        selectedUnit[0] = unitArray[idx];
                        form.btnPickUnit.setText(selectedUnit[0]);
                        d.dismiss();
                    })
                    .setNegativeButton("إلغاء", null)
                    .show();
        });

        AlertDialog.Builder builder = new AlertDialog.Builder(activity)
                .setTitle(existing == null ? "إضافة صنف جديد" : "تعديل الصنف")
                .setView(form.getRoot())
                .setPositiveButton("حفظ", null)
                .setNegativeButton("إلغاء", null);

        if (existing != null) {
            builder.setNeutralButton("حذف", (d, w) -> confirmDelete(
                    activity,
                    "حذف الصنف",
                    "هل تريد حذف الصنف «" + existing.name + "» نهائياً؟",
                    () -> DatabaseManager.getInstance(activity).deleteItem(existing.id),
                    "تم حذف الصنف",
                    onChanged
            ));
        }

        AlertDialog dialog = builder.create();
        dialog.setOnShowListener(ignored -> {
            Button saveBtn = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
            saveBtn.setOnClickListener(v -> {
                String name = textOf(form.etItemName);
                String price = textOf(form.etItemPrice);
                String qty = textOf(form.etItemQty);
                String unit = selectedUnit[0];
                saveBtn.setEnabled(false);

                UiUtils.runInBackground(() -> {
                    try {
                        DatabaseManager db = DatabaseManager.getInstance(activity);
                        if (existing == null) {
                            db.addQuickItem(name, unit, price, qty);
                        } else {
                            db.updateItem(existing.id, name, unit, price, qty);
                        }
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                dialog.dismiss();
                                Toast.makeText(activity, existing == null ? "تمت إضافة الصنف" : "تم تعديل الصنف", Toast.LENGTH_SHORT).show();
                                if (onChanged != null) {
                                    onChanged.run();
                                }
                            }
                        });
                    } catch (Throwable e) {
                        AppMetrics.recordError("QuickAddDialogs.item", e);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                saveBtn.setEnabled(true);
                                Toast.makeText(activity, safeMsg(e), Toast.LENGTH_LONG).show();
                            }
                        });
                    }
                });
            });
        });
        dialog.show();
    }

    public static void showCustomerDialog(Activity activity, CustomerRecord existing, Runnable onChanged) {
        showPartyDialog(
                activity,
                true,
                existing == null ? -1L : existing.id,
                existing == null ? "" : existing.name,
                existing == null ? "" : existing.phone,
                onChanged
        );
    }

    public static void showSupplierDialog(Activity activity, SupplierRecord existing, Runnable onChanged) {
        showPartyDialog(
                activity,
                false,
                existing == null ? -1L : existing.id,
                existing == null ? "" : existing.name,
                existing == null ? "" : existing.phone,
                onChanged
        );
    }

    private static void showPartyDialog(
            Activity activity,
            boolean isCustomer,
            long existingId,
            String existingName,
            String existingPhone,
            Runnable onChanged
    ) {
        if (!UiUtils.isActivityAlive(activity)) {
            return;
        }
        boolean isEdit = existingId > 0L;
        DialogPartyFormBinding form = DialogPartyFormBinding.inflate(LayoutInflater.from(activity));
        form.tvPartyNameLabel.setText(isCustomer ? "اسم العميل" : "اسم المورد");
        if (isEdit) {
            form.etPartyName.setText(existingName);
            form.etPartyPhone.setText(existingPhone);
        }

        String title;
        if (isCustomer) {
            title = isEdit ? "تعديل العميل" : "إضافة عميل جديد";
        } else {
            title = isEdit ? "تعديل المورد" : "إضافة مورد جديد";
        }

        AlertDialog.Builder builder = new AlertDialog.Builder(activity)
                .setTitle(title)
                .setView(form.getRoot())
                .setPositiveButton("حفظ", null)
                .setNegativeButton("إلغاء", null);

        if (isEdit) {
            builder.setNeutralButton("حذف", (d, w) -> confirmDelete(
                    activity,
                    isCustomer ? "حذف العميل" : "حذف المورد",
                    "هل تريد حذف «" + existingName + "»؟",
                    () -> {
                        DatabaseManager db = DatabaseManager.getInstance(activity);
                        if (isCustomer) {
                            db.deleteCustomer(existingId);
                        } else {
                            db.deleteSupplier(existingId);
                        }
                    },
                    isCustomer ? "تم حذف العميل" : "تم حذف المورد",
                    onChanged
            ));
        }

        AlertDialog dialog = builder.create();
        dialog.setOnShowListener(ignored -> {
            Button saveBtn = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
            saveBtn.setOnClickListener(v -> {
                String name = textOf(form.etPartyName);
                String phone = textOf(form.etPartyPhone);
                saveBtn.setEnabled(false);

                UiUtils.runInBackground(() -> {
                    try {
                        DatabaseManager db = DatabaseManager.getInstance(activity);
                        if (isCustomer) {
                            if (isEdit) {
                                db.updateCustomer(existingId, name, phone);
                            } else {
                                db.addQuickCustomer(name, phone);
                            }
                        } else {
                            if (isEdit) {
                                db.updateSupplier(existingId, name, phone);
                            } else {
                                db.addQuickSupplier(name, phone);
                            }
                        }
                        String okMsg = isCustomer
                                ? (isEdit ? "تم تعديل العميل" : "تمت إضافة العميل")
                                : (isEdit ? "تم تعديل المورد" : "تمت إضافة المورد");
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                dialog.dismiss();
                                Toast.makeText(activity, okMsg, Toast.LENGTH_SHORT).show();
                                if (onChanged != null) {
                                    onChanged.run();
                                }
                            }
                        });
                    } catch (Throwable e) {
                        AppMetrics.recordError("QuickAddDialogs.party", e);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                saveBtn.setEnabled(true);
                                Toast.makeText(activity, safeMsg(e), Toast.LENGTH_LONG).show();
                            }
                        });
                    }
                });
            });
        });
        dialog.show();
    }

    public static void showExpenseDialog(Activity activity, ExpenseRecord existing, Runnable onChanged) {
        if (!UiUtils.isActivityAlive(activity)) {
            return;
        }
        DialogExpenseFormBinding form = DialogExpenseFormBinding.inflate(LayoutInflater.from(activity));
        if (existing != null) {
            form.etExpenseCategory.setText(existing.category);
            form.etExpenseAmount.setText(existing.amount);
            form.etExpenseDescription.setText(existing.description);
        }

        AlertDialog.Builder builder = new AlertDialog.Builder(activity)
                .setTitle(existing == null ? "إضافة مصروف يومي" : "تعديل المصروف")
                .setView(form.getRoot())
                .setPositiveButton("حفظ", null)
                .setNegativeButton("إلغاء", null);

        if (existing != null) {
            builder.setNeutralButton("حذف", (d, w) -> confirmDelete(
                    activity,
                    "حذف المصروف",
                    "هل تريد حذف المصروف «" + existing.category + "»؟",
                    () -> DatabaseManager.getInstance(activity).deleteExpense(existing.id),
                    "تم حذف المصروف",
                    onChanged
            ));
        }

        AlertDialog dialog = builder.create();
        dialog.setOnShowListener(ignored -> {
            Button saveBtn = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
            saveBtn.setOnClickListener(v -> {
                String category = textOf(form.etExpenseCategory);
                String amount = textOf(form.etExpenseAmount);
                String desc = textOf(form.etExpenseDescription);
                saveBtn.setEnabled(false);

                UiUtils.runInBackground(() -> {
                    try {
                        DatabaseManager db = DatabaseManager.getInstance(activity);
                        if (existing == null) {
                            db.addQuickExpense(category, amount, desc);
                        } else {
                            db.updateExpense(existing.id, category, amount, desc);
                        }
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                dialog.dismiss();
                                Toast.makeText(activity, existing == null ? "تم تسجيل المصروف" : "تم تعديل المصروف", Toast.LENGTH_SHORT).show();
                                if (onChanged != null) {
                                    onChanged.run();
                                }
                            }
                        });
                    } catch (Throwable e) {
                        AppMetrics.recordError("QuickAddDialogs.expense", e);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                saveBtn.setEnabled(true);
                                Toast.makeText(activity, safeMsg(e), Toast.LENGTH_LONG).show();
                            }
                        });
                    }
                });
            });
        });
        dialog.show();
    }

    public static void showEntryDialog(Activity activity, Runnable onChanged) {
        if (!UiUtils.isActivityAlive(activity)) {
            return;
        }
        DialogEntryFormBinding form = DialogEntryFormBinding.inflate(LayoutInflater.from(activity));
        AlertDialog dialog = new AlertDialog.Builder(activity)
                .setTitle("إضافة سجل جديد")
                .setView(form.getRoot())
                .setPositiveButton("حفظ", null)
                .setNegativeButton("إلغاء", null)
                .create();

        dialog.setOnShowListener(ignored -> {
            Button saveBtn = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
            saveBtn.setOnClickListener(v -> {
                String name = textOf(form.etEntryName);
                saveBtn.setEnabled(false);
                UiUtils.runInBackground(() -> {
                    try {
                        DatabaseManager.getInstance(activity).insertEntry(name);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                dialog.dismiss();
                                Toast.makeText(activity, "تم حفظ السجل", Toast.LENGTH_SHORT).show();
                                if (onChanged != null) {
                                    onChanged.run();
                                }
                            }
                        });
                    } catch (Throwable e) {
                        AppMetrics.recordError("QuickAddDialogs.entry", e);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                saveBtn.setEnabled(true);
                                Toast.makeText(activity, safeMsg(e), Toast.LENGTH_LONG).show();
                            }
                        });
                    }
                });
            });
        });
        dialog.show();
    }

    private static void confirmDelete(
            Activity activity,
            String title,
            String message,
            Runnable deleteAction,
            String successMessage,
            Runnable onChanged
    ) {
        new AlertDialog.Builder(activity)
                .setTitle(title)
                .setMessage(message)
                .setPositiveButton("نعم، حذف", (d, w) -> UiUtils.runInBackground(() -> {
                    try {
                        deleteAction.run();
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                Toast.makeText(activity, successMessage, Toast.LENGTH_SHORT).show();
                                if (onChanged != null) {
                                    onChanged.run();
                                }
                            }
                        });
                    } catch (Throwable e) {
                        AppMetrics.recordError("QuickAddDialogs.delete", e);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(activity)) {
                                UiUtils.showErrorDialog(activity, "تعذر الحذف", e);
                            }
                        });
                    }
                }))
                .setNegativeButton("إلغاء", null)
                .show();
    }

    private static String textOf(android.widget.EditText editText) {
        return editText.getText() == null ? "" : editText.getText().toString();
    }

    private static String safeMsg(Throwable e) {
        if (e == null || e.getMessage() == null || e.getMessage().trim().isEmpty()) {
            return "حدث خطأ أثناء الحفظ";
        }
        return e.getMessage().trim();
    }
}
