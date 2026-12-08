import 'dart:async';

import 'package:flutter/material.dart';

import '../services/database_helper.dart';
import '../models/category_model.dart';
import '../models/salary_cycle.dart';
import '../theme/theme_constants.dart';
import '../components/custom_card.dart';
import '../components/custom_input.dart';
import '../components/custom_button.dart';
import '../components/choice_picker_field.dart';
import '../components/ledger_marks.dart';

class BudgetScreen extends StatefulWidget {
  final bool isEmbedded;
  const BudgetScreen({super.key, this.isEmbedded = false});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  List<Category> _categories = [];
  Map<int, double> _spending = {};
  Map<int, double> _incomeMap = {};
  double _totalBudgetLimit = 0.0;
  double _totalSpent = 0.0;
  double _totalUnbudgetedSpent = 0.0;
  double _totalIncomeThisCycle = 0.0;
  int _salaryDay = 1;
  bool _isLoading = true;
  String _selectedTab = 'expense'; // 'expense' or 'income'

  @override
  void initState() {
    super.initState();
    unawaited(_loadBudgets());
    DatabaseHelper.dataRevision.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    DatabaseHelper.dataRevision.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) {
      unawaited(_loadBudgets());
    }
  }

  Future<void> _loadBudgets() async {
    if (_categories.isEmpty) {
      setState(() => _isLoading = true);
    }
    final categories = await DatabaseHelper.instance.readAllCategories();
    final salaryDay = await DatabaseHelper.instance.getSalaryDay();
    final cycle = SalaryCycle.resolve(salaryDay: salaryDay);
    final monthlySpending = await DatabaseHelper.instance
        .getMonthlySpendingByCategoryId(cycle: cycle);
    final monthlyIncome = await DatabaseHelper.instance
        .getMonthlyIncomeByCategoryId(cycle: cycle);
    final totalCycleExpense = await DatabaseHelper.instance
        .getTotalSpendingForSalaryCycle(cycle);
    double totalBudgetLimit = 0;
    double totalSpent = 0;
    final Map<int, double> spendingMap = {};

    for (var cat in categories.where((c) => c.isExpense)) {
      final budget = cat.monthlyBudget;
      final hasBudget = budget != null && budget > 0;
      if (hasBudget) {
        totalBudgetLimit += budget;
      }
      if (cat.id != null) {
        final spent = monthlySpending[cat.id!] ?? 0.0;
        spendingMap[cat.id!] = spent;
        if (hasBudget) {
          totalSpent += spent;
        }
      }
    }

    // Unbudgeted = all cycle expenses outside of budgeted categories (includes unbudgeted categories, uncategorized transactions, and deleted categories)
    final double totalUnbudgetedSpent = (totalCycleExpense - totalSpent).clamp(
      0.0,
      double.infinity,
    );

    double totalIncome = 0;
    for (var cat in categories.where((c) => c.isIncome)) {
      if (cat.id != null) {
        totalIncome += monthlyIncome[cat.id!] ?? 0.0;
      }
    }

    if (mounted) {
      setState(() {
        _categories = categories;
        _spending = spendingMap;
        _incomeMap = monthlyIncome;
        _totalBudgetLimit = totalBudgetLimit;
        _totalSpent = totalSpent;
        _totalUnbudgetedSpent = totalUnbudgetedSpent;
        _totalIncomeThisCycle = totalIncome;
        _salaryDay = salaryDay;
        _isLoading = false;
      });
    }
  }

  void _showCategoryDialog({Category? category}) {
    final isEditing = category != null;
    final nameController = TextEditingController(
      text: isEditing ? category.name : '',
    );
    final budgetController = TextEditingController(
      text: isEditing && category.monthlyBudget != null
          ? category.monthlyBudget!.toStringAsFixed(0)
          : '',
    );
    String type = isEditing ? category.type : _selectedTab;
    final formKey = GlobalKey<FormState>();

    unawaited(
      showDialog(
        context: context,
        builder: (dialogCtx) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final isExpense = type == 'expense';

              return AlertDialog(
                backgroundColor: isDark
                    ? AppColors.darkSurface
                    : AppColors.white,
                shape: const RoundedRectangleBorder(
                  borderRadius: AppBorderRadius.xlargeBorder,
                ),
                title: Text(
                  isEditing
                      ? (isExpense
                            ? 'Edit expense category'
                            : 'Edit income category')
                      : (isExpense
                            ? 'Add expense category'
                            : 'Add income category'),
                  style: AppTypography.titleLarge,
                ),
                content: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isEditing) ...[
                          AppChoicePickerField<String>(
                            label: 'Category type',
                            initialValue: type,
                            items: const [
                              AppChoiceItem(
                                value: 'expense',
                                label: 'Expense category',
                                icon: Icons.arrow_upward_rounded,
                              ),
                              AppChoiceItem(
                                value: 'income',
                                label: 'Income category',
                                icon: Icons.arrow_downward_rounded,
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() => type = val);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        CustomInputField(
                          controller: nameController,
                          label: 'Category name',
                          hint: isExpense
                              ? 'e.g. Groceries, Entertainment'
                              : 'e.g. Salary, Freelance, Rental',
                          prefixIcon: Icons.category_outlined,
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Please enter a category name'
                              : null,
                        ),
                        if (isExpense) ...[
                          const SizedBox(height: AppSpacing.md),
                          CustomInputField(
                            controller: budgetController,
                            label: 'Monthly budget target',
                            hint: 'Optional, e.g. 5000',
                            prefixText: '₹ ',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: (value) {
                              if (value != null &&
                                  value.trim().isNotEmpty &&
                                  double.tryParse(value.trim()) == null) {
                                return 'Please enter a valid number';
                              }
                              return null;
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  if (isEditing)
                    TextButton(
                      onPressed: () {
                        Navigator.pop(dialogCtx);
                        unawaited(_deleteCategory(category.id!));
                      },
                      child: const Text(
                        'Delete',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: const Text('Cancel'),
                  ),
                  CustomButton(
                    label: isEditing ? 'Update' : 'Add',
                    width: 100,
                    onPressed: () async {
                      if (formKey.currentState!.validate()) {
                        final name = nameController.text.trim();
                        final budgetText = budgetController.text.trim();
                        final budget = (isExpense && budgetText.isNotEmpty)
                            ? double.tryParse(budgetText)
                            : null;

                        if (isEditing) {
                          await DatabaseHelper.instance.updateCategory(
                            Category(
                              id: category.id,
                              name: name,
                              type: type,
                              monthlyBudget: budget,
                            ),
                          );
                        } else {
                          await DatabaseHelper.instance.createCategory(
                            Category(
                              name: name,
                              type: type,
                              monthlyBudget: budget,
                            ),
                          );
                        }
                        if (!mounted || !dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx);
                        unawaited(_loadBudgets());
                      }
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _deleteCategory(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete category?'),
        content: const Text(
          'This will remove the category. Past transactions will remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await DatabaseHelper.instance.deleteCategory(id);
      unawaited(_loadBudgets());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalProgress = _totalBudgetLimit > 0
        ? (_totalSpent / _totalBudgetLimit)
        : 0.0;
    final remainingTotal = (_totalBudgetLimit - _totalSpent).clamp(
      0.0,
      double.infinity,
    );

    final cycle = SalaryCycle.resolve(salaryDay: _salaryDay);
    final expenseCategories = _categories.where((c) => c.isExpense).toList();
    final incomeCategories = _categories.where((c) => c.isIncome).toList();

    return Scaffold(
      backgroundColor: widget.isEmbedded ? Colors.transparent : null,
      appBar: (!widget.isEmbedded && Navigator.canPop(context))
          ? AppBar(
              title: const Text('Monthly budgets'),
              actions: [
                IconButton(
                  tooltip: _selectedTab == 'expense'
                      ? 'Add budget'
                      : 'Add category',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: _showCategoryDialog,
                ),
              ],
            )
          : null,
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: isDark ? AppColors.emerald400 : AppColors.emerald700,
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadBudgets,
              color: isDark ? AppColors.emerald400 : AppColors.emerald700,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: [
                  // Segmented control: expense vs income categories
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                    child: SegmentedButton<String>(
                      key: const Key('budget_tab_segmented_button'),
                      segments: const [
                        ButtonSegment<String>(
                          value: 'expense',
                          label: Text('Expense categories'),
                        ),
                        ButtonSegment<String>(
                          value: 'income',
                          label: Text('Income categories'),
                        ),
                      ],
                      selected: {_selectedTab},
                      onSelectionChanged: (newSelection) {
                        setState(() => _selectedTab = newSelection.first);
                      },
                    ),
                  ),

                  if (_selectedTab == 'expense') ...[
                    // 1. Top summary card
                    _buildBudgetHeaderCard(
                      isDark,
                      totalProgress,
                      remainingTotal,
                      cycle,
                    ),
                    const SizedBox(height: AppSpacing.xxxl),

                    // 2. Section title with action
                    _buildSectionHeader(
                      isDark,
                      title: 'Category allocations',
                      count: expenseCategories.length,
                      buttonKey: const Key('budget_add_pill_btn'),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Summary spend chips (in budgets vs outside budgets vs total)
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _buildSpendChip(
                          'Spent in budgets',
                          AppFormatters.currency(_totalSpent),
                          isDark,
                        ),
                        _buildSpendChip(
                          'Spent outside budgets',
                          AppFormatters.currency(_totalUnbudgetedSpent),
                          isDark,
                        ),
                        _buildSpendChip(
                          'Total cycle outflow',
                          AppFormatters.currency(
                            _totalSpent + _totalUnbudgetedSpent,
                          ),
                          isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // 3. Category list
                    if (expenseCategories.isEmpty)
                      _buildEmptyState(
                        isDark,
                        icon: Icons.pie_chart_outline_rounded,
                        title: 'No expense categories yet',
                        body: 'Add categories like Groceries, Rent, or Transport. You can optionally set monthly budgets to track spending limits.',
                      )
                    else
                      ...expenseCategories.map((cat) {
                        final spent = _spending[cat.id] ?? 0.0;
                        return _buildBudgetItem(cat, spent, isDark);
                      }),
                  ] else ...[
                    // 1. Income summary card
                    _buildIncomeHeaderCard(isDark, cycle),
                    const SizedBox(height: AppSpacing.xxxl),

                    // 2. Section title with action
                    _buildSectionHeader(
                      isDark,
                      title: 'Income streams',
                      count: incomeCategories.length,
                      buttonKey: const Key('income_add_pill_btn'),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // 3. Income category list
                    if (incomeCategories.isEmpty)
                      _buildEmptyState(
                        isDark,
                        icon: Icons.savings_outlined,
                        title: 'No income categories yet',
                        body: 'Add income sources like Salary, Freelance, or Rental.',
                      )
                    else
                      ...incomeCategories.map((cat) {
                        final income = _incomeMap[cat.id] ?? 0.0;
                        return _buildIncomeItem(cat, income, isDark);
                      }),
                  ],
                ],
              ),
            ),
    );
  }

  Color _text(bool isDark) => isDark ? AppColors.darkText : AppColors.gray900;
  Color _secondary(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray600;
  Color _muted(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray500;

  BoxDecoration _cardDecoration(bool isDark) => BoxDecoration(
    color: isDark ? AppColors.darkSurface : AppColors.white,
    borderRadius: AppBorderRadius.largeBorder,
    border: Border.all(
      color: isDark ? AppColors.darkBorder : AppColors.gray200,
    ),
    boxShadow: isDark ? [] : [AppShadows.subtle],
  );

  Widget _buildSectionHeader(
    bool isDark, {
    required String title,
    required int count,
    required Key buttonKey,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTypography.titleLarge),
              Text(
                count == 1 ? '1 category' : '$count categories',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
            ],
          ),
        ),
        FilledButton.icon(
          key: buttonKey,
          onPressed: _showCategoryDialog,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add category'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(
    bool isDark, {
    required IconData icon,
    required String title,
    required String body,
  }) {
    return CustomCard(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              Icon(icon, size: 32, color: _muted(isDark)),
              const SizedBox(height: AppSpacing.md),
              Text(title, style: AppTypography.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                body,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium.copyWith(
                  color: _secondary(isDark),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: _showCategoryDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add category'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryAvatar(Category cat, bool isDark) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray100,
        shape: BoxShape.circle,
      ),
      child: Icon(
        CategoryStyle.getStyle(cat.name).icon,
        size: 18,
        color: _secondary(isDark),
      ),
    );
  }

  Widget _buildEditButton(Category cat, bool isDark) {
    return IconButton(
      icon: Icon(Icons.edit_outlined, size: 18, color: _secondary(isDark)),
      padding: const EdgeInsets.all(AppSpacing.xs),
      constraints: const BoxConstraints(
        minWidth: AppComponentSizes.minTouchTarget,
        minHeight: AppComponentSizes.minTouchTarget,
      ),
      tooltip: 'Edit category',
      onPressed: () => _showCategoryDialog(category: cat),
    );
  }

  Widget _buildInfoTooltip(String message, bool isDark) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      child: Icon(Icons.info_outline_rounded, size: 16, color: _muted(isDark)),
    );
  }

  Widget _buildIncomeHeaderCard(bool isDark, SalaryCycle cycle) {
    return Container(
      decoration: _cardDecoration(isDark),
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Total income this cycle',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              _buildInfoTooltip(
                'Cycle: ${cycle.cycleLabel} • ${cycle.resetCountdownText}',
                isDark,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            AppFormatters.currency(_totalIncomeThisCycle),
            style: AppTypography.displayLarge.copyWith(
              color: AppColors.success,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIncomeItem(Category cat, double income, bool isDark) {
    return CustomCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        children: [
          _buildCategoryAvatar(cat, isDark),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cat.name,
                  style: AppTypography.titleMedium.copyWith(
                    color: _text(isDark),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Income category',
                  style: AppTypography.bodySmall.copyWith(
                    color: _secondary(isDark),
                  ),
                ),
              ],
            ),
          ),
          Text(
            income > 0 ? '+${AppFormatters.currency(income)}' : '₹0 earned',
            style: AppTypography.titleMedium.copyWith(
              color: income > 0 ? AppColors.success : _secondary(isDark),
            ),
          ),
          _buildEditButton(cat, isDark),
        ],
      ),
    );
  }

  Widget _buildBudgetHeaderCard(
    bool isDark,
    double totalProgress,
    double remainingTotal,
    SalaryCycle cycle,
  ) {
    final isOver = totalProgress > 1.0;
    final overCount = _categories.where((c) {
      final cap = c.monthlyBudget ?? 0;
      return cap > 0 && (_spending[c.id] ?? 0) > cap;
    }).length;
    final status = isOver
        ? 'Over budget'
        : overCount > 0
        ? '$overCount over budget'
        : 'On track';
    final emerald = isDark ? AppColors.emerald400 : AppColors.emerald700;

    return Container(
      decoration: _cardDecoration(isDark),
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Total monthly budget',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              _buildInfoTooltip(
                'Cycle: ${cycle.cycleLabel} • ${cycle.resetCountdownText} • Zero rollover across cycles',
                isDark,
              ),
              const Spacer(),
              Text(
                status,
                style: AppTypography.bodySmall.copyWith(
                  color: isOver || overCount > 0
                      ? AppColors.danger
                      : _secondary(isDark),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            AppFormatters.currency(_totalBudgetLimit),
            style: AppTypography.displayLarge.copyWith(color: _text(isDark)),
          ),
          const SizedBox(height: AppSpacing.xs),
          const DoubleRule(width: 40, color: AppColors.emerald600),
          const SizedBox(height: AppSpacing.lg),

          ClipRRect(
            borderRadius: AppBorderRadius.pillBorder,
            child: LinearProgressIndicator(
              value: totalProgress.clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: isDark
                  ? AppColors.darkSurfaceElevated
                  : AppColors.gray100,
              valueColor: AlwaysStoppedAnimation<Color>(
                isOver ? AppColors.danger : emerald,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spent so far',
                      style: AppTypography.bodySmall.copyWith(
                        color: _secondary(isDark),
                      ),
                    ),
                    Text(
                      AppFormatters.currency(_totalSpent),
                      style: AppTypography.titleMedium.copyWith(
                        color: isOver ? AppColors.danger : _text(isDark),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Remaining',
                      style: AppTypography.bodySmall.copyWith(
                        color: _secondary(isDark),
                      ),
                    ),
                    Text(
                      AppFormatters.currency(remainingTotal),
                      style: AppTypography.titleMedium.copyWith(color: emerald),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isOver) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.danger,
                  size: 18,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Total spend exceeds budget by ${AppFormatters.currency(_totalSpent - _totalBudgetLimit)}. Resets on ${cycle.resetCountdownText.toLowerCase()}.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetItem(Category cat, double spent, bool isDark) {
    final budget = cat.monthlyBudget;
    if (budget == null) {
      return CustomCard(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Row(
          children: [
            _buildCategoryAvatar(cat, isDark),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                cat.name,
                style: AppTypography.titleMedium.copyWith(color: _text(isDark)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'Spent ${AppFormatters.currency(spent)}',
              style: AppTypography.titleMedium.copyWith(color: _text(isDark)),
            ),
            _buildEditButton(cat, isDark),
          ],
        ),
      );
    }

    final progress = budget > 0 ? spent / budget : 0.0;
    final isOver = progress > 1.0;
    final remaining = (budget - spent).clamp(0.0, double.infinity);
    final fill = isOver
        ? AppColors.danger
        : (isDark ? AppColors.emerald400 : AppColors.emerald700);

    return CustomCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: avatar, name, spent / budget, edit
          Row(
            children: [
              _buildCategoryAvatar(cat, isDark),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cat.name,
                      style: AppTypography.titleMedium.copyWith(
                        color: _text(isDark),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      isOver
                          ? 'Over budget by ${AppFormatters.currency(spent - budget)}'
                          : '${AppFormatters.currency(remaining)} left of ${AppFormatters.currency(budget)}',
                      style: AppTypography.bodySmall.copyWith(
                        color: isOver ? AppColors.danger : _secondary(isDark),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppFormatters.currency(spent),
                    style: AppTypography.titleMedium.copyWith(
                      color: isOver ? AppColors.danger : _text(isDark),
                    ),
                  ),
                  Text(
                    'of ${AppFormatters.currency(budget)}',
                    style: AppTypography.bodySmall.copyWith(
                      color: _secondary(isDark),
                    ),
                  ),
                ],
              ),
              _buildEditButton(cat, isDark),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Row 2: progress bar
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: AppBorderRadius.pillBorder,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      begin: 0.0,
                      end: progress.clamp(0.0, 1.0),
                    ),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    builder: (context, animatedVal, _) =>
                        LinearProgressIndicator(
                          value: animatedVal,
                          minHeight: 6,
                          backgroundColor: isDark
                              ? AppColors.darkSurfaceElevated
                              : AppColors.gray100,
                          valueColor: AlwaysStoppedAnimation<Color>(fill),
                        ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: AppTypography.bodySmall.copyWith(
                  color: isOver ? AppColors.danger : _secondary(isDark),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (isOver) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              '+${AppFormatters.currency(spent - budget)} over limit',
              style: AppTypography.bodySmall.copyWith(color: AppColors.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSpendChip(String label, String amount, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray100,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: AppTypography.bodySmall.copyWith(color: _secondary(isDark)),
          ),
          Text(
            amount,
            style: AppTypography.bodySmall.copyWith(
              color: _text(isDark),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
