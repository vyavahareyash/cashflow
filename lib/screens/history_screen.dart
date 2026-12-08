import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/database_helper.dart';
import '../theme/theme_constants.dart';
import '../components/custom_card.dart';
import '../components/choice_picker_field.dart';
import '../components/app_dialogs.dart';
import '../components/export_backup_dialog.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> _transactions = [];
  bool _isLoading = true;
  String _searchQuery = '';
  Set<String> _selectedTypes = {};
  Set<String> _selectedCategories = {};
  DateTime? _startDate;
  DateTime? _endDate;
  DateTime? _selectedPeriod;
  String? _errorMessage;

  static const _transactionTypes = <String, String>{
    'expense': 'Expenses',
    'income': 'Income',
    'transfer': 'Transfers',
    'goal_lock': 'Goal locks',
    'goal_unlock': 'Goal unlocks',
    'goal_payment': 'Goal payments',
    'cc_payment': 'Card bill payments',
    'cc_lock': 'Card locks',
    'cc_unlock': 'Card unlocks',
  };

  @override
  void initState() {
    super.initState();
    unawaited(_loadTransactions());
    DatabaseHelper.dataRevision.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    DatabaseHelper.dataRevision.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) {
      unawaited(_loadTransactions());
    }
  }

  Future<void> _loadTransactions() async {
    setState(() => _isLoading = true);
    try {
      final data = await DatabaseHelper.instance.getTransactionHistory(
        startDate: _startDate,
        endDate: _endDate,
      );
      final filteredData = data.where((transaction) {
        final type = transaction['type'] as String?;
        final category = transaction['category_name'] as String?;
        return (_selectedTypes.isEmpty || _selectedTypes.contains(type)) &&
            (_selectedCategories.isEmpty ||
                _selectedCategories.contains(category));
      }).toList();
      if (mounted) {
        setState(() {
          _transactions = filteredData;
          _isLoading = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Unable to load transaction history.';
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error loading history: $e')));
      }
    }
  }

  Future<void> _openFilters() async {
    final categories =
        (await DatabaseHelper.instance.readAllCategories())
            .map((category) => category.name)
            .toSet()
            .toList()
          ..sort();
    final draftTypes = {..._selectedTypes};
    final draftCategories = {..._selectedCategories};
    DateTime? draftStart = _startDate;
    DateTime? draftEnd = _endDate;
    var selectedTab = 0;
    if (!mounted) return;

    final result =
        await showModalBottomSheet<
          ({
            Set<String> types,
            Set<String> categories,
            DateTime? start,
            DateTime? end,
          })
        >(
          context: context,
          isScrollControlled: true,
          builder: (sheetContext) {
            return StatefulBuilder(
              builder: (context, setSheetState) {
                Future<void> selectDuration() async {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                    initialDateRange: draftStart != null && draftEnd != null
                        ? DateTimeRange(start: draftStart!, end: draftEnd!)
                        : null,
                  );
                  if (picked != null) {
                    setSheetState(() {
                      draftStart = picked.start;
                      draftEnd = picked.end;
                    });
                  }
                }

                final options = selectedTab == 0
                    ? categories
                    : _transactionTypes.keys.toList();
                final labels = selectedTab == 0
                    ? {for (final category in categories) category: category}
                    : _transactionTypes;
                final selected = selectedTab == 0
                    ? draftCategories
                    : draftTypes;

                return SafeArea(
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.7,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.md,
                            AppSpacing.sm,
                            AppSpacing.sm,
                          ),
                          child: Row(
                            children: [
                              const Text(
                                'Filters',
                                style: AppTypography.titleLarge,
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: 'Close filters',
                                onPressed: () => Navigator.pop(sheetContext),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              NavigationRail(
                                selectedIndex: selectedTab,
                                onDestinationSelected: (index) =>
                                    setSheetState(() => selectedTab = index),
                                labelType: NavigationRailLabelType.all,
                                destinations: const [
                                  NavigationRailDestination(
                                    icon: Icon(Icons.category_outlined),
                                    selectedIcon: Icon(Icons.category_rounded),
                                    label: Text('Category'),
                                  ),
                                  NavigationRailDestination(
                                    icon: Icon(Icons.swap_vert_rounded),
                                    selectedIcon: Icon(Icons.swap_vert_rounded),
                                    label: Text('Type'),
                                  ),
                                ],
                              ),
                              const VerticalDivider(width: 1),
                              Expanded(
                                child: ListView(
                                  padding: const EdgeInsets.all(AppSpacing.lg),
                                  children: [
                                    Text(
                                      selectedTab == 0
                                          ? 'Choose categories'
                                          : 'Choose transaction types',
                                      style: AppTypography.titleMedium,
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    ...options.map(
                                      (option) => CheckboxListTile(
                                        value: selected.contains(option),
                                        title: Text(labels[option] ?? option),
                                        contentPadding: EdgeInsets.zero,
                                        onChanged: (value) {
                                          setSheetState(() {
                                            if (value == true) {
                                              selected.add(option);
                                            } else {
                                              selected.remove(option);
                                            }
                                          });
                                        },
                                      ),
                                    ),
                                    const Divider(height: AppSpacing.xl),
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                        Icons.date_range_rounded,
                                      ),
                                      title: const Text('Duration'),
                                      subtitle: Text(
                                        draftStart == null || draftEnd == null
                                            ? 'Any date'
                                            : '${DateFormat('MMM d, yyyy').format(draftStart!)} - ${DateFormat('MMM d, yyyy').format(draftEnd!)}',
                                      ),
                                      trailing: const Icon(
                                        Icons.chevron_right_rounded,
                                      ),
                                      onTap: selectDuration,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Row(
                            children: [
                              TextButton(
                                onPressed: () => setSheetState(() {
                                  draftTypes.clear();
                                  draftCategories.clear();
                                  draftStart = null;
                                  draftEnd = null;
                                }),
                                child: const Text('Clear all'),
                              ),
                              const Spacer(),
                              FilledButton(
                                onPressed: () => Navigator.pop(sheetContext, (
                                  types: {...draftTypes},
                                  categories: {...draftCategories},
                                  start: draftStart,
                                  end: draftEnd,
                                )),
                                child: const Text('Apply filters'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );

    if (result != null && mounted) {
      setState(() {
        _selectedTypes = result.types;
        _selectedCategories = result.categories;
        _startDate = result.start;
        _endDate = result.end;
      });
      await _loadTransactions();
    }
  }

  Future<void> _exportCSV() async {
    try {
      final defaultDir = kIsWeb
          ? ''
          : await DatabaseHelper.instance.getDefaultBackupDirectory();
      final effectiveDir = await DatabaseHelper.instance
          .getEffectiveBackupDirectory();
      if (!mounted) return;

      final isDark = Theme.of(context).brightness == Brightness.dark;
      final result = await showDialog<ExportDialogResult>(
        context: context,
        builder: (dialogCtx) => ExportBackupDialog(
          isDark: isDark,
          defaultDirectory: defaultDir,
          initialDirectory: effectiveDir,
          initialFormat: ExportFormat.csv,
          fixedFormat: true,
          title: 'Export transactions CSV',
          initialFileName: 'cashflow_transactions.csv',
        ),
      );

      if (result == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('CSV export cancelled')));
        }
        return;
      }

      if (!kIsWeb) {
        if (result.directory == defaultDir) {
          await DatabaseHelper.instance.setCustomBackupPath(null);
        } else {
          await DatabaseHelper.instance.setCustomBackupPath(result.directory);
        }
      }

      final path = await DatabaseHelper.instance.exportTransactionsAsCSV(
        destinationDirectory: result.directory.isEmpty
            ? null
            : result.directory,
        fileName: result.fileName,
      );
      if (!mounted) return;
      if (path != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('CSV exported to:\n$path')));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Export failed'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Widget _buildQuickFilterChip(
    String label,
    bool isSelected,
    VoidCallback onTap,
    bool isDark,
  ) {
    final accent = isDark ? AppColors.emerald400 : AppColors.emerald700;
    return FilterChip(
      label: Text(
        label,
        style: AppTypography.labelMedium.copyWith(
          color: isSelected
              ? accent
              : (isDark ? AppColors.darkTextSecondary : AppColors.gray600),
        ),
      ),
      selected: isSelected,
      onSelected: (_) => onTap(),
      mouseCursor: SystemMouseCursors.click,
      showCheckmark: false,
      selectedColor: isDark
          ? AppColors.darkSurfaceElevated
          : AppColors.emerald50,
      visualDensity: VisualDensity.compact,
    );
  }

  String _transactionLabel(String type) {
    switch (type) {
      case 'cc_payment':
        return 'Card bill payment';
      case 'cc_lock':
        return 'Card lock';
      case 'cc_unlock':
        return 'Card unlock';
      default:
        return _transactionTypes[type] ?? 'Transaction';
    }
  }

  bool _isCredit(String type) => type == 'income';

  bool _isEarmarkOrTransfer(String type) =>
      type == 'transfer' ||
      type == 'goal_lock' ||
      type == 'goal_unlock' ||
      type == 'cc_lock' ||
      type == 'cc_unlock';

  void _setPeriod(DateTime? period) {
    setState(() {
      _selectedPeriod = period;
      if (period != null) {
        _startDate = DateTime(period.year, period.month, 1);
        _endDate = DateTime(period.year, period.month + 1, 0, 23, 59, 59);
      } else {
        _startDate = null;
        _endDate = null;
      }
    });
    unawaited(_loadTransactions());
  }

  void _stepPeriod(int monthDelta) {
    final current =
        _selectedPeriod ??
        DateTime(DateTime.now().year, DateTime.now().month, 1);
    final next = DateTime(current.year, current.month + monthDelta, 1);
    _setPeriod(next);
  }

  Future<void> _pickPeriodMonthYear() async {
    final current = _selectedPeriod ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (picked != null) {
      _setPeriod(DateTime(picked.year, picked.month, 1));
    }
  }

  Future<void> _deleteTransaction(Map<String, dynamic> tx) async {
    final id = tx['id'] as int;
    final type = tx['type'] as String? ?? 'expense';
    final amount = (tx['amount'] as num).toDouble();
    final accountName = tx['account_name'] as String? ?? 'Account';
    final destName = tx['destination_account_name'] as String? ?? 'Destination';

    String title;
    String content;
    String actionText;

    switch (type) {
      case 'expense':
        title = 'Delete expense?';
        content =
            'This will delete the expense and refund ${AppFormatters.currency(amount)} back to $accountName.';
        actionText = 'Delete & refund';
        break;
      case 'income':
        title = 'Delete income?';
        content =
            'This will delete the income and deduct ${AppFormatters.currency(amount)} from $accountName.';
        actionText = 'Delete & deduct';
        break;
      case 'transfer':
        title = 'Delete transfer?';
        content =
            'This will reverse the transfer by returning ${AppFormatters.currency(amount)} to $accountName and deducting it from $destName.';
        actionText = 'Delete & revert';
        break;
      case 'goal_lock':
        title = 'Delete goal lock?';
        content =
            'This will delete the lock record and release ${AppFormatters.currency(amount)} back to spendable funds.';
        actionText = 'Delete & release';
        break;
      case 'goal_unlock':
        title = 'Delete goal unlock?';
        content =
            'This will delete the unlock record and re-lock ${AppFormatters.currency(amount)} into the goal.';
        actionText = 'Delete & re-lock';
        break;
      case 'goal_payment':
        title = 'Delete goal payment?';
        content =
            'This will refund ${AppFormatters.currency(amount)} to $accountName and restore the locked goal balance.';
        actionText = 'Delete & restore';
        break;
      case 'cc_payment':
        title = 'Delete card bill payment?';
        content =
            'This will reverse the bill payment: refund ${AppFormatters.currency(amount)} to $destName and restore liability on $accountName.';
        actionText = 'Delete & reverse';
        break;
      case 'cc_lock':
        title = 'Delete card lock?';
        content =
            'This will delete the card lock record and release ${AppFormatters.currency(amount)} back to spendable bank funds.';
        actionText = 'Delete & release';
        break;
      case 'cc_unlock':
        title = 'Delete card unlock?';
        content =
            'This will delete the card unlock record and re-lock ${AppFormatters.currency(amount)} for credit card bill payment.';
        actionText = 'Delete & re-lock';
        break;
      default:
        title = 'Delete transaction?';
        content =
            'This will delete the transaction and update account balances.';
        actionText = 'Delete';
        break;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm_delete_transaction_btn'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              actionText,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await DatabaseHelper.instance.deleteTransaction(id);
        await _loadTransactions();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Transaction deleted and balances updated.'),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error deleting transaction: $e')),
        );
      }
    }
  }

  Future<void> _showEditTransactionDialog(Map<String, dynamic> tx) async {
    final type = tx['type'] as String? ?? 'expense';
    if (type == 'cc_payment' || type == 'cc_lock' || type == 'cc_unlock') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Card bill payment and lock records cannot be edited directly. Delete to reverse instead.',
          ),
        ),
      );
      return;
    }
    final isTransfer = type == 'transfer';
    final isGoal =
        type == 'goal_lock' || type == 'goal_unlock' || type == 'goal_payment';

    final accounts = await DatabaseHelper.instance.readAllAccounts();
    final categories = await DatabaseHelper.instance.readAllCategories();

    final amountNum = (tx['amount'] as num).toDouble();
    final amountController = TextEditingController(
      text: amountNum.truncateToDouble() == amountNum
          ? amountNum.toStringAsFixed(0)
          : amountNum.toStringAsFixed(2),
    );
    final noteController = TextEditingController(
      text: tx['note'] as String? ?? '',
    );

    DateTime selectedDate =
        DateTime.tryParse(tx['date'] as String? ?? '') ?? DateTime.now();
    int selectedAccountId = tx['account_id'] as int;
    int? selectedDestAccountId = tx['destination_account_id'] as int?;
    int? selectedCategoryId = tx['category_id'] as int?;

    final filteredCategories = categories.where((c) {
      if (type == 'income') return c.isIncome;
      if (type == 'expense') return c.isExpense;
      return true;
    }).toList();

    if (!accounts.any((a) => a.id == selectedAccountId) &&
        accounts.isNotEmpty) {
      selectedAccountId = accounts.first.id!;
    }
    if (isTransfer &&
        selectedDestAccountId != null &&
        !accounts.any((a) => a.id == selectedDestAccountId)) {
      selectedDestAccountId = accounts
          .where((a) => a.id != selectedAccountId)
          .firstOrNull
          ?.id;
    }
    if (selectedCategoryId != null &&
        !filteredCategories.any((c) => c.id == selectedCategoryId)) {
      selectedCategoryId = null;
    }

    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (_, setDialogState) {
            return Container(
              padding: EdgeInsets.only(
                left: AppSpacing.lg,
                right: AppSpacing.lg,
                top: AppSpacing.lg,
                bottom:
                    MediaQuery.of(sheetContext).viewInsets.bottom +
                    AppSpacing.lg,
              ),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.white,
                borderRadius: const BorderRadius.vertical(
                  top: AppBorderRadius.xlarge,
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Edit ${_transactionLabel(type)}',
                          style: AppTypography.titleLarge,
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (isGoal && tx['goal_name'] != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurfaceElevated
                              : AppColors.gray100,
                          borderRadius: AppBorderRadius.smallBorder,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.savings_outlined,
                              size: 18,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.gray600,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                'Goal: ${tx['goal_name']}',
                                style: AppTypography.bodyMedium.copyWith(
                                  color: isDark
                                      ? AppColors.darkText
                                      : AppColors.gray900,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    TextField(
                      key: const Key('edit_transaction_amount_field'),
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount',
                        prefixText: '₹ ',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.calendar_today_outlined,
                        size: 20,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.gray600,
                      ),
                      title: const Text('Transaction date'),
                      subtitle: Text(
                        DateFormat('yyyy-MM-dd').format(selectedDate),
                      ),
                      trailing: const Icon(Icons.arrow_drop_down_rounded),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: sheetContext,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                    ),
                    const Divider(),
                    AppChoicePickerField<int>(
                      key: const Key('edit_transaction_account_dropdown'),
                      label: isTransfer ? 'Source account' : 'Account',
                      sheetTitle: isTransfer
                          ? 'Select source account'
                          : 'Select account',
                      initialValue: selectedAccountId,
                      items: accounts.map((a) {
                        return AppChoiceItem<int>(
                          value: a.id!,
                          label: a.name,
                          subtitle: AppFormatters.compactCurrency(a.balance),
                          icon: a.isCreditCard
                              ? Icons.credit_card_rounded
                              : Icons.account_balance_wallet_rounded,
                          iconColor: isDark
                              ? AppColors.darkTextSecondary
                              : AppColors.gray600,
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => selectedAccountId = val);
                        }
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (isTransfer) ...[
                      AppChoicePickerField<int>(
                        key: const Key(
                          'edit_transaction_dest_account_dropdown',
                        ),
                        label: 'Destination account',
                        sheetTitle: 'Select destination account',
                        initialValue: selectedDestAccountId,
                        items: accounts
                            .where((a) => a.id != selectedAccountId)
                            .map((a) {
                              return AppChoiceItem<int>(
                                value: a.id!,
                                label: a.name,
                                subtitle: AppFormatters.compactCurrency(
                                  a.balance,
                                ),
                                icon: a.isCreditCard
                                    ? Icons.credit_card_rounded
                                    : Icons.account_balance_wallet_rounded,
                                iconColor: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.gray600,
                              );
                            })
                            .toList(),
                        onChanged: (val) {
                          setDialogState(() => selectedDestAccountId = val);
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (!isTransfer &&
                        type != 'goal_lock' &&
                        type != 'goal_unlock' &&
                        filteredCategories.isNotEmpty) ...[
                      AppChoicePickerField<int?>(
                        key: const Key('edit_transaction_category_dropdown'),
                        label: 'Category',
                        sheetTitle: 'Select category',
                        initialValue:
                            filteredCategories.any(
                              (c) => c.id == selectedCategoryId,
                            )
                            ? selectedCategoryId
                            : null,
                        items: [
                          AppChoiceItem<int?>(
                            value: null,
                            label: 'Uncategorized',
                            icon: Icons.label_off_outlined,
                            iconColor: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.gray600,
                          ),
                          ...filteredCategories.map((c) {
                            final style = CategoryStyle.getStyle(c.name);
                            return AppChoiceItem<int?>(
                              value: c.id,
                              label: c.name,
                              icon: style.icon,
                              iconColor: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.gray600,
                            );
                          }),
                        ],
                        onChanged: (val) {
                          setDialogState(() => selectedCategoryId = val);
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    TextField(
                      key: const Key('edit_transaction_note_field'),
                      controller: noteController,
                      decoration: const InputDecoration(
                        labelText: 'Note / description',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    FilledButton(
                      key: const Key('edit_transaction_save_btn'),
                      onPressed: () async {
                        final parsed = double.tryParse(
                          amountController.text.trim(),
                        );
                        if (parsed == null || parsed <= 0) {
                          await AppDialogs.showWarning(
                            sheetContext,
                            message:
                                'Please enter a valid amount greater than 0',
                          );
                          return;
                        }
                        if (isTransfer && selectedDestAccountId == null) {
                          await AppDialogs.showWarning(
                            sheetContext,
                            message: 'Please select a destination account',
                          );
                          return;
                        }

                        try {
                          await DatabaseHelper.instance.updateTransaction(
                            id: tx['id'],
                            amount: parsed,
                            date: selectedDate.toIso8601String(),
                            accountId: selectedAccountId,
                            destinationAccountId: selectedDestAccountId,
                            categoryId: selectedCategoryId,
                            note: noteController.text.trim(),
                          );
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                          }
                          await _loadTransactions();
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Transaction updated successfully.',
                              ),
                            ),
                          );
                        } catch (e) {
                          if (sheetContext.mounted) {
                            await AppDialogs.showWarning(
                              sheetContext,
                              message: 'Error updating transaction: $e',
                            );
                          }
                        }
                      },
                      child: const Text('Save changes'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final filtered = _transactions.where((tx) {
      final note = (tx['note'] as String? ?? '').toLowerCase();
      final category = (tx['category_name'] as String? ?? '').toLowerCase();
      final account = (tx['account_name'] as String? ?? '').toLowerCase();
      final goal = (tx['goal_name'] as String? ?? '').toLowerCase();
      final q = _searchQuery.toLowerCase();
      return q.isEmpty ||
          note.contains(q) ||
          category.contains(q) ||
          account.contains(q) ||
          goal.contains(q);
    }).toList();

    double totalOutflow = 0;
    double totalInflow = 0;
    for (final tx in filtered) {
      final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
      final type = tx['type'] as String? ?? 'expense';
      if (type == 'expense' || type == 'goal_payment' || type == 'cc_payment') {
        totalOutflow += amt;
      } else if (type == 'income') {
        totalInflow += amt;
      }
    }
    final netCashflow = totalInflow - totalOutflow;

    // Group transactions by day, newest first
    final Map<DateTime, List<Map<String, dynamic>>> grouped = {};
    for (var tx in filtered) {
      final date = DateTime.tryParse(tx['date']) ?? DateTime.now();
      final dayKey = DateTime(date.year, date.month, date.day);
      grouped.putIfAbsent(dayKey, () => []).add(tx);
    }

    final sortedDays = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    final textPrimary = isDark ? AppColors.darkText : AppColors.gray900;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.gray600;
    final textMuted = isDark ? AppColors.darkTextSecondary : AppColors.gray500;
    final hairline = isDark ? AppColors.darkBorder : AppColors.gray200;
    final cardShadow = isDark ? null : AppShadows.subtle;
    final hasAdvancedFilters =
        _selectedCategories.isNotEmpty || _startDate != null;

    Widget summaryFigure(String label, String value, Color color) {
      return Expanded(
        child: Column(
          children: [
            Text(
              label,
              style: AppTypography.bodySmall.copyWith(color: textMuted),
            ),
            const SizedBox(height: AppSpacing.xs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: AppTypography.titleMedium.copyWith(color: color),
              ),
            ),
          ],
        ),
      );
    }

    final filterAndSummaryWidgets = <Widget>[
      // Search & Action Row
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('activity_ledger_search_field'),
              onChanged: (val) => setState(() => _searchQuery = val),
              decoration: InputDecoration(
                hintText: 'Search by note, category, account…',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: textMuted,
                ),
                filled: true,
                fillColor: isDark ? AppColors.darkSurface : AppColors.white,
                border: OutlineInputBorder(
                  borderRadius: AppBorderRadius.smallBorder,
                  borderSide: BorderSide(color: hairline),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          IconButton(
            key: const Key('activity_ledger_export_csv_btn'),
            icon: Icon(Icons.download_rounded, size: 20, color: textSecondary),
            tooltip: 'Export CSV',
            style: IconButton.styleFrom(
              backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: AppBorderRadius.smallBorder,
                side: BorderSide(color: hairline),
              ),
              minimumSize: const Size(48, 48),
            ),
            onPressed: _exportCSV,
          ),
          const SizedBox(width: AppSpacing.sm),
          IconButton(
            key: const Key('activity_ledger_open_filters_btn'),
            icon: Icon(
              Icons.tune_rounded,
              size: 20,
              color: hasAdvancedFilters
                  ? (isDark ? AppColors.emerald400 : AppColors.emerald700)
                  : textSecondary,
            ),
            tooltip: 'More filters',
            style: IconButton.styleFrom(
              backgroundColor: hasAdvancedFilters
                  ? (isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.emerald50)
                  : (isDark ? AppColors.darkSurface : AppColors.white),
              shape: RoundedRectangleBorder(
                borderRadius: AppBorderRadius.smallBorder,
                side: BorderSide(color: hairline),
              ),
              minimumSize: const Size(48, 48),
            ),
            onPressed: _openFilters,
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),

      // Horizontal Quick Filter Chips Row
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _buildQuickFilterChip('All', _selectedTypes.isEmpty, () {
              setState(() => _selectedTypes.clear());
              unawaited(_loadTransactions());
            }, isDark),
            const SizedBox(width: AppSpacing.sm),
            _buildQuickFilterChip(
              'Expenses',
              _selectedTypes.length == 1 && _selectedTypes.contains('expense'),
              () {
                setState(() {
                  if (_selectedTypes.contains('expense')) {
                    _selectedTypes.clear();
                  } else {
                    _selectedTypes = {'expense'};
                  }
                });
                unawaited(_loadTransactions());
              },
              isDark,
            ),
            const SizedBox(width: AppSpacing.sm),
            _buildQuickFilterChip(
              'Income',
              _selectedTypes.length == 1 && _selectedTypes.contains('income'),
              () {
                setState(() {
                  if (_selectedTypes.contains('income')) {
                    _selectedTypes.clear();
                  } else {
                    _selectedTypes = {'income'};
                  }
                });
                unawaited(_loadTransactions());
              },
              isDark,
            ),
            const SizedBox(width: AppSpacing.sm),
            _buildQuickFilterChip(
              'Transfers',
              _selectedTypes.length == 1 && _selectedTypes.contains('transfer'),
              () {
                setState(() {
                  if (_selectedTypes.contains('transfer')) {
                    _selectedTypes.clear();
                  } else {
                    _selectedTypes = {'transfer'};
                  }
                });
                unawaited(_loadTransactions());
              },
              isDark,
            ),
            const SizedBox(width: AppSpacing.sm),
            _buildQuickFilterChip(
              'Goal locks',
              _selectedTypes.contains('goal_lock') ||
                  _selectedTypes.contains('goal_unlock'),
              () {
                setState(() {
                  if (_selectedTypes.contains('goal_lock')) {
                    _selectedTypes.clear();
                  } else {
                    _selectedTypes = {
                      'goal_lock',
                      'goal_unlock',
                      'goal_payment',
                    };
                  }
                });
                unawaited(_loadTransactions());
              },
              isDark,
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.lg),

      // Period Selector & Summary Card
      CustomCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        shadow: cardShadow,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: AppSpacing.xs,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('activity_ledger_prev_period_btn'),
                      icon: Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: textSecondary,
                      ),
                      tooltip: 'Previous month',
                      onPressed: () => _stepPeriod(-1),
                      visualDensity: VisualDensity.compact,
                    ),
                    InkWell(
                      key: const Key('activity_ledger_pick_period_btn'),
                      mouseCursor: SystemMouseCursors.click,
                      borderRadius: AppBorderRadius.smallBorder,
                      onTap: _pickPeriodMonthYear,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: AppSpacing.xs,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _selectedPeriod == null
                                  ? Icons.all_inclusive_rounded
                                  : Icons.calendar_month_outlined,
                              size: 18,
                              color: textSecondary,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              _selectedPeriod == null
                                  ? 'All time'
                                  : DateFormat('MMMM yyyy')
                                        .format(_selectedPeriod!),
                              style: AppTypography.titleMedium.copyWith(
                                color: textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('activity_ledger_next_period_btn'),
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: textSecondary,
                      ),
                      tooltip: 'Next month',
                      onPressed: () => _stepPeriod(1),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                TextButton(
                  key: const Key('activity_ledger_toggle_all_time_btn'),
                  style: TextButton.styleFrom(foregroundColor: textSecondary),
                  onPressed: () => _setPeriod(
                    _selectedPeriod == null
                        ? DateTime(DateTime.now().year, DateTime.now().month, 1)
                        : null,
                  ),
                  child: Text(
                    _selectedPeriod == null ? 'Show month' : 'All time',
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, color: hairline),
            const SizedBox(height: AppSpacing.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                summaryFigure(
                  'Outflow',
                  '−${AppFormatters.compactCurrency(totalOutflow)}',
                  textPrimary,
                ),
                summaryFigure(
                  'Inflow',
                  '+${AppFormatters.compactCurrency(totalInflow)}',
                  AppColors.success,
                ),
                summaryFigure(
                  'Net',
                  '${netCashflow >= 0 ? '+' : '−'}${AppFormatters.compactCurrency(netCashflow.abs())}',
                  textPrimary,
                ),
                summaryFigure('Count', '${filtered.length}', textPrimary),
              ],
            ),
          ],
        ),
      ),
    ];

    Widget buildRow(Map<String, dynamic> tx) {
      final categoryName = tx['category_name'] ?? 'General';
      final accountName = tx['account_name'] ?? 'Account';
      final amount = (tx['amount'] as num?)?.toDouble() ?? 0.0;
      final note = tx['note'] as String?;
      final type = tx['type'] as String? ?? 'expense';
      final goalName = tx['goal_name'] as String?;
      final destinationName = tx['destination_account_name'] as String?;
      final detail = destinationName == null
          ? accountName
          : '$accountName → $destinationName';
      final label = _transactionLabel(type);

      final isGoalTx =
          type == 'goal_lock' ||
          type == 'goal_unlock' ||
          type == 'goal_payment';
      String tileTitle;
      String tileSubtitle;

      if (isGoalTx) {
        final planDisplay = goalName ?? label;
        final catInfo =
            (type == 'goal_payment' &&
                categoryName != 'General' &&
                categoryName.isNotEmpty)
            ? ' · $categoryName'
            : '';
        if (note != null && note.isNotEmpty) {
          tileTitle = note;
          tileSubtitle = '$label · Goal: $planDisplay$catInfo · $detail';
        } else {
          tileTitle = planDisplay;
          tileSubtitle = '$label$catInfo · $detail';
        }
      } else {
        if (note != null && note.isNotEmpty) {
          tileTitle = note;
          tileSubtitle =
              '${type == 'expense' ? categoryName : label} · $detail';
        } else {
          tileTitle = type == 'expense' ? categoryName : label;
          tileSubtitle = detail;
        }
      }

      final avatarLabel = type == 'expense' ? categoryName : label;

      return SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurfaceElevated
                      : AppColors.gray100,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  CategoryStyle.getStyle(avatarLabel).icon,
                  size: 18,
                  color: textSecondary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tileTitle,
                      style: AppTypography.bodyMedium.copyWith(
                        color: textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      tileSubtitle,
                      style: AppTypography.bodySmall.copyWith(color: textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                '${_isCredit(type)
                    ? '+'
                    : _isEarmarkOrTransfer(type)
                    ? ''
                    : '−'}${AppFormatters.currency(amount)}',
                style: AppTypography.bodyMedium.copyWith(
                  color: _isCredit(type)
                      ? AppColors.success
                      : _isEarmarkOrTransfer(type)
                      ? textSecondary
                      : textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              PopupMenuButton<String>(
                key: Key('options_tx_${tx['id']}'),
                icon: Icon(Icons.more_vert_rounded, size: 18, color: textMuted),
                tooltip: 'Transaction options',
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                constraints: const BoxConstraints(),
                splashRadius: 16,
                color: isDark ? AppColors.darkSurface : AppColors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: AppBorderRadius.smallBorder,
                  side: BorderSide(color: hairline, width: 1),
                ),
                onSelected: (value) {
                  if (value == 'edit') {
                    unawaited(_showEditTransactionDialog(tx));
                  } else if (value == 'delete') {
                    unawaited(_deleteTransaction(tx));
                  }
                },
                itemBuilder: (context) => [
                  if (tx['type'] != 'cc_payment' &&
                      tx['type'] != 'cc_lock' &&
                      tx['type'] != 'cc_unlock')
                    PopupMenuItem(
                      value: 'edit',
                      height: 36,
                      child: Row(
                        children: [
                          Icon(
                            Icons.edit_outlined,
                            size: 16,
                            color: textSecondary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            'Edit',
                            style: AppTypography.labelMedium.copyWith(
                              color: textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    height: 36,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.delete_outline_rounded,
                          size: 16,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'Delete',
                          style: AppTypography.labelMedium.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final transactionWidgets = <Widget>[
      if (filtered.isEmpty)
        CustomCard(
          shadow: cardShadow,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Column(
              children: [
                Icon(Icons.receipt_long_outlined, size: 32, color: textMuted),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'No transactions found',
                  style: AppTypography.bodyMedium.copyWith(
                    color: textSecondary,
                  ),
                ),
              ],
            ),
          ),
        )
      else
        ...sortedDays.map((day) {
          final txs = grouped[day]!;
          // Day total = money in minus money out; transfers and locks only move funds.
          double dayNet = 0;
          for (final t in txs) {
            final amt = (t['amount'] as num?)?.toDouble() ?? 0.0;
            final type = t['type'] as String? ?? 'expense';
            if (type == 'income') {
              dayNet += amt;
            } else if (type == 'expense' ||
                type == 'goal_payment' ||
                type == 'cc_payment') {
              dayNet -= amt;
            }
          }
          final sameYear = day.year == DateTime.now().year;

          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xs,
                    0,
                    AppSpacing.xs,
                    AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          DateFormat(
                            sameYear ? 'EEE, d MMM' : 'EEE, d MMM yyyy',
                          ).format(day),
                          style: AppTypography.bodySmall.copyWith(
                            color: textMuted,
                          ),
                        ),
                      ),
                      if (dayNet != 0)
                        Text(
                          '${dayNet > 0 ? '+' : '−'}${AppFormatters.currency(dayNet.abs())}',
                          style: AppTypography.bodySmall.copyWith(
                            color: textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                CustomCard(
                  padding: EdgeInsets.zero,
                  shadow: cardShadow,
                  child: Column(
                    children: [
                      for (var i = 0; i < txs.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: AppSpacing.lg + 36 + AppSpacing.md,
                            color: hairline,
                          ),
                        buildRow(txs[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
    ];

    return Scaffold(
      appBar: (Scaffold.maybeOf(context) == null && Navigator.canPop(context))
          ? AppBar(
              title: const Text(
                'Activity ledger',
                style: AppTypography.titleLarge,
              ),
            )
          : null,
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.emerald700),
            )
          : _errorMessage != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_errorMessage!),
                  const SizedBox(height: AppSpacing.md),
                  FilledButton.icon(
                    onPressed: _loadTransactions,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final isWide = AppBreakpoints.isWideWidth(constraints.maxWidth);

                return RefreshIndicator(
                  onRefresh: _loadTransactions,
                  color: AppColors.emerald700,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? AppSpacing.xl : AppSpacing.lg,
                      isWide ? AppSpacing.lg : AppSpacing.lg,
                      isWide ? AppSpacing.xl : AppSpacing.lg,
                      AppSpacing.xxxl,
                    ),
                    children: isWide
                        ? [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: filterAndSummaryWidgets,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xxl),
                                Expanded(
                                  flex: 7,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: transactionWidgets,
                                  ),
                                ),
                              ],
                            ),
                          ]
                        : [
                            ...filterAndSummaryWidgets,
                            const SizedBox(height: AppSpacing.xxl),
                            ...transactionWidgets,
                          ],
                  ),
                );
              },
            ),
    );
  }
}
