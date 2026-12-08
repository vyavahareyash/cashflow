import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

import '../models/category_model.dart';
import '../models/salary_cycle.dart';
import '../services/database_helper.dart';
import '../theme/theme_constants.dart';
import '../components/custom_card.dart';

enum AnalyticsPeriodMode { cycle, custom, ytd }

class AnalyticsScreen extends StatefulWidget {
  final int? initialIndex;

  const AnalyticsScreen({super.key, this.initialIndex});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  Map<String, double> _categorySpending = {};
  final Set<String> _hiddenCategories = {};
  Map<String, double> _monthlySpendings = {};
  Map<String, double> _trendMonthlySpendings = {};
  List<Category> _categories = [];
  int? _selectedTrendCategoryId;
  int _trendMonths = 6;
  AnalyticsPeriodMode _periodMode = AnalyticsPeriodMode.cycle;
  bool _isYtd = false;
  SalaryCycle? _currentCycle;
  Map<String, double> _ytdCashflow = {};
  DateTime _startDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _endDate = DateTime.now();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _startDate = DateTime(today.year, today.month, 1);
    _endDate = today;
    unawaited(_loadAllData());
    DatabaseHelper.dataRevision.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    DatabaseHelper.dataRevision.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) {
      unawaited(_loadAllData());
    }
  }

  Future<void> _loadAllData() async {
    if (_categorySpending.isEmpty) {
      setState(() => _isLoading = true);
    }

    final db = DatabaseHelper.instance;
    final now = DateTime.now();
    final categories = await db.readAllCategories(type: 'expense');
    final salaryDay = await db.getSalaryDay();
    final cycle = SalaryCycle.resolve(salaryDay: salaryDay, today: now);

    if (_periodMode == AnalyticsPeriodMode.cycle) {
      _startDate = cycle.cycleStart;
      _endDate = cycle.cycleEnd;
    }

    if (_periodMode == AnalyticsPeriodMode.ytd) {
      final categoryData = await db.getYtdSpendingByCategory(year: now.year);
      final monthlyData = await db.getYtdMonthlySpendings(year: now.year);
      final cashflowData = await db.getYtdCashflowSummary(year: now.year);
      final trendData = _selectedTrendCategoryId != null
          ? await db.getYtdMonthlySpendings(
              year: now.year,
              categoryId: _selectedTrendCategoryId,
            )
          : monthlyData;
      if (mounted) {
        setState(() {
          _categories = categories;
          _currentCycle = cycle;
          _isYtd = true;
          _categorySpending = categoryData;
          _monthlySpendings = monthlyData;
          _trendMonthlySpendings = trendData;
          _ytdCashflow = cashflowData;
          _hiddenCategories.removeWhere(
            (c) => !_categorySpending.containsKey(c),
          );
          _isLoading = false;
        });
      }
    } else {
      final categoryData = await db.getSpendingByCategoryForDateRange(
        startDate: _startDate,
        endDate: _endDate,
      );
      final monthlyData = await db.getMonthlySpendings(months: 6);
      final trendData = _selectedTrendCategoryId != null
          ? await db.getMonthlySpendings(
              months: _trendMonths,
              categoryId: _selectedTrendCategoryId,
            )
          : (_trendMonths == 6
                ? monthlyData
                : await db.getMonthlySpendings(months: _trendMonths));
      if (mounted) {
        setState(() {
          _categories = categories;
          _currentCycle = cycle;
          _isYtd = false;
          _categorySpending = categoryData;
          _monthlySpendings = monthlyData;
          _trendMonthlySpendings = trendData;
          _hiddenCategories.removeWhere(
            (c) => !_categorySpending.containsKey(c),
          );
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _onTrendCategoryChanged(int? newCategoryId) async {
    setState(() {
      _selectedTrendCategoryId = newCategoryId;
    });
    final db = DatabaseHelper.instance;
    final now = DateTime.now();
    final trendData = _isYtd
        ? await db.getYtdMonthlySpendings(
            year: now.year,
            categoryId: newCategoryId,
          )
        : await db.getMonthlySpendings(
            months: _trendMonths,
            categoryId: newCategoryId,
          );
    if (mounted) {
      setState(() {
        _trendMonthlySpendings = trendData;
      });
    }
  }

  Future<void> _onTrendMonthsChanged(int months) async {
    if (_trendMonths == months) return;
    setState(() {
      _trendMonths = months;
    });
    final db = DatabaseHelper.instance;
    final trendData = await db.getMonthlySpendings(
      months: months,
      categoryId: _selectedTrendCategoryId,
    );
    if (mounted) {
      setState(() {
        _trendMonthlySpendings = trendData;
      });
    }
  }

  Future<void> _selectDuration() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
    );

    if (picked != null) {
      setState(() {
        _periodMode = AnalyticsPeriodMode.custom;
        _isYtd = false;
        _startDate = picked.start;
        _endDate = picked.end;
      });
      await _loadAllData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: Navigator.canPop(context)
          ? AppBar(
              title: const Text(
                'Spending analytics',
                style: AppTypography.titleLarge,
              ),
            )
          : null,
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: _accent(isDark)))
          : _buildAnalyticsTab(isDark),
    );
  }

  Color _accent(bool isDark) =>
      isDark ? AppColors.emerald400 : AppColors.emerald700;
  Color _text(bool isDark) => isDark ? AppColors.darkText : AppColors.gray900;
  Color _secondary(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray600;
  Color _muted(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray500;
  Color _hairline(bool isDark) =>
      isDark ? AppColors.darkBorder : AppColors.gray200;
  Color _raised(bool isDark) =>
      isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;

  // ==========================================
  // TAB 2: SPENDING ANALYTICS & CHARTS
  // ==========================================
  Widget _buildAnalyticsTab(bool isDark) {
    return RefreshIndicator(
      onRefresh: _loadAllData,
      color: _accent(isDark),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxxl,
        ),
        children: [
          // Month Selector Card
          _buildMonthSelectorCard(isDark),
          const SizedBox(height: AppSpacing.lg),

          // YTD Cashflow Summary Card
          if (_isYtd) ...[
            _buildYtdSummaryCard(isDark),
            const SizedBox(height: AppSpacing.lg),
          ],

          // Category breakdown
          if (_categorySpending.isNotEmpty)
            _buildCategoryDistributionCard(isDark)
          else
            CustomCard(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    children: [
                      Icon(
                        Icons.pie_chart_outline_rounded,
                        size: 32,
                        color: _muted(isDark),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'No spending logged for this period',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodyMedium.copyWith(
                          color: _secondary(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),

          // Monthly Trends Chart
          if (_monthlySpendings.isNotEmpty) ...[
            _buildMonthlyTrendsCard(isDark),
            const SizedBox(height: AppSpacing.lg),
          ],

          // Average / peak stats
          _buildSpendingStatsGrid(isDark),
        ],
      ),
    );
  }

  Widget _buildMonthSelectorCard(bool isDark) {
    final cycle = _currentCycle;
    final secondaryStyle = AppTypography.bodySmall.copyWith(
      color: _secondary(isDark),
    );
    return CustomCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xxs),
            decoration: BoxDecoration(
              color: _raised(isDark),
              borderRadius: AppBorderRadius.smallBorder,
            ),
            child: Row(
              children: [
                _buildPeriodTab(
                  label: 'Current cycle',
                  isSelected: _periodMode == AnalyticsPeriodMode.cycle,
                  isDark: isDark,
                  onTap: () {
                    if (_periodMode != AnalyticsPeriodMode.cycle) {
                      setState(() {
                        _periodMode = AnalyticsPeriodMode.cycle;
                        _isYtd = false;
                        _isLoading = true;
                      });
                      unawaited(_loadAllData());
                    }
                  },
                ),
                _buildPeriodTab(
                  label: 'Custom range',
                  isSelected: _periodMode == AnalyticsPeriodMode.custom,
                  isDark: isDark,
                  onTap: () {
                    if (_periodMode != AnalyticsPeriodMode.custom) {
                      setState(() {
                        _periodMode = AnalyticsPeriodMode.custom;
                        _isYtd = false;
                        _isLoading = true;
                      });
                      unawaited(_loadAllData());
                    }
                  },
                ),
                _buildPeriodTab(
                  label: 'Year to date',
                  isSelected: _periodMode == AnalyticsPeriodMode.ytd,
                  isDark: isDark,
                  onTap: () {
                    if (_periodMode != AnalyticsPeriodMode.ytd) {
                      setState(() {
                        _periodMode = AnalyticsPeriodMode.ytd;
                        _isYtd = true;
                        _isLoading = true;
                      });
                      unawaited(_loadAllData());
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _periodMode == AnalyticsPeriodMode.cycle
                          ? 'Active salary cycle'
                          : (_periodMode == AnalyticsPeriodMode.ytd
                                ? 'Cumulative period'
                                : 'Custom spending period'),
                      style: secondaryStyle,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      _periodMode == AnalyticsPeriodMode.cycle && cycle != null
                          ? '${cycle.cycleLabel} (${cycle.resetCountdownText})'
                          : (_periodMode == AnalyticsPeriodMode.ytd
                                ? 'Jan 1, ${DateTime.now().year} – ${DateFormat('MMM d, yyyy').format(DateTime.now())}'
                                : '${DateFormat('MMM d, yyyy').format(_startDate)} – ${DateFormat('MMM d, yyyy').format(_endDate)}'),
                      style: AppTypography.titleMedium.copyWith(
                        color: _text(isDark),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (_periodMode == AnalyticsPeriodMode.custom)
                IconButton(
                  tooltip: 'Change duration',
                  onPressed: _selectDuration,
                  icon: Icon(
                    Icons.date_range_rounded,
                    size: 20,
                    color: _secondary(isDark),
                  ),
                )
              else if (_periodMode == AnalyticsPeriodMode.cycle &&
                  cycle != null)
                Text('Day ${cycle.salaryDay} anchor', style: secondaryStyle)
              else
                Text('${DateTime.now().year} YTD', style: secondaryStyle),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodTab({
    required String label,
    required bool isSelected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.darkSurface : AppColors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: isSelected && !isDark ? [AppShadows.subtle] : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTypography.labelMedium.copyWith(
              color: isSelected ? _accent(isDark) : _secondary(isDark),
              fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _buildYtdSummaryCard(bool isDark) {
    final inflow = _ytdCashflow['inflow'] ?? 0.0;
    final outflow = _ytdCashflow['outflow'] ?? 0.0;
    final netSavings = _ytdCashflow['netSavings'] ?? 0.0;
    final savingsRate = _ytdCashflow['savingsRate'] ?? 0.0;
    final isNetPositive = netSavings >= 0;

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'YTD cashflow summary',
                  style: AppTypography.titleMedium.copyWith(
                    color: _text(isDark),
                  ),
                ),
              ),
              Text(
                '${savingsRate.toStringAsFixed(1)}% saved',
                style: AppTypography.bodySmall.copyWith(
                  color: savingsRate < 0
                      ? AppColors.danger
                      : _secondary(isDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: _buildYtdMetricItem(
                  'Inflow',
                  AppFormatters.currency(inflow),
                  AppColors.success,
                  isDark,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _buildYtdMetricItem(
                  'Outflow',
                  AppFormatters.currency(outflow),
                  _text(isDark),
                  isDark,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _buildYtdMetricItem(
                  'Net savings',
                  AppFormatters.currency(netSavings),
                  isNetPositive ? _text(isDark) : AppColors.danger,
                  isDark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildYtdMetricItem(
    String label,
    String value,
    Color color,
    bool isDark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodySmall.copyWith(color: _secondary(isDark)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          style: AppTypography.titleMedium.copyWith(color: color),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildCategoryDistributionCard(bool isDark) {
    // Already ranked: the query orders categories by total, highest first.
    final categoryEntries = _categorySpending.entries.toList();
    final visibleEntries = categoryEntries
        .where((e) => !_hiddenCategories.contains(e.key))
        .toList();

    double visibleTotal = 0.0;
    for (var v in visibleEntries) {
      visibleTotal += v.value;
    }

    final faded = isDark ? AppColors.gray600 : AppColors.gray400;

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Spending by category',
                  style: AppTypography.titleMedium.copyWith(
                    color: _text(isDark),
                  ),
                ),
              ),
              if (_hiddenCategories.isNotEmpty) ...[
                GestureDetector(
                  onTap: () => setState(_hiddenCategories.clear),
                  child: Text(
                    'Reset',
                    style: AppTypography.bodySmall.copyWith(
                      color: _secondary(isDark),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
              ],
              Text(
                'Total: ${AppFormatters.currency(visibleTotal)}',
                style: AppTypography.bodySmall.copyWith(
                  color: _text(isDark),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            visibleEntries.isEmpty
                ? 'All categories hidden. Tap a row to restore it.'
                : 'Tap a category to leave it out of the total',
            style: AppTypography.bodySmall.copyWith(color: _muted(isDark)),
          ),
          const SizedBox(height: AppSpacing.md),

          // Ranked list with thin share bars
          ...categoryEntries.map((entry) {
            final isHidden = _hiddenCategories.contains(entry.key);
            final color = CategoryStyle.getStyle(entry.key).color;
            final share = visibleTotal > 0 && !isHidden
                ? entry.value / visibleTotal
                : 0.0;

            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: AppBorderRadius.smallBorder,
                onTap: () {
                  setState(() {
                    if (isHidden) {
                      _hiddenCategories.remove(entry.key);
                    } else {
                      _hiddenCategories.add(entry.key);
                    }
                  });
                },
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: isHidden ? 0.5 : 1.0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                      horizontal: AppSpacing.xs,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: isHidden ? null : color,
                                border: isHidden
                                    ? Border.all(color: faded)
                                    : null,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                entry.key,
                                style: AppTypography.bodyMedium.copyWith(
                                  decoration: isHidden
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: isHidden ? faded : _text(isDark),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              isHidden
                                  ? '— '
                                  : '${(share * 100).toStringAsFixed(1)}% ',
                              style: AppTypography.bodySmall.copyWith(
                                color: _muted(isDark),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              AppFormatters.currency(entry.value),
                              style: AppTypography.bodyMedium.copyWith(
                                fontWeight: FontWeight.w500,
                                color: isHidden ? faded : _text(isDark),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Icon(
                              isHidden
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 16,
                              color: _muted(isDark),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Padding(
                          padding: const EdgeInsets.only(left: AppSpacing.lg),
                          child: ClipRRect(
                            borderRadius: AppBorderRadius.pillBorder,
                            child: LinearProgressIndicator(
                              value: share.clamp(0.0, 1.0),
                              minHeight: 6,
                              backgroundColor: _raised(isDark),
                              valueColor: AlwaysStoppedAnimation<Color>(color),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildMonthlyTrendsCard(bool isDark) {
    final sortedMonths = _trendMonthlySpendings.keys.toList()..sort();
    final maxSpendFromData = (_trendMonthlySpendings.values.isEmpty
        ? 1.0
        : _trendMonthlySpendings.values.reduce((a, b) => a > b ? a : b));

    double baselineBudget = 0.0;
    if (_selectedTrendCategoryId == null) {
      for (final cat in _categories) {
        if (cat.monthlyBudget != null && cat.monthlyBudget! > 0) {
          baselineBudget += cat.monthlyBudget!;
        }
      }
    } else {
      final selectedCat = _categories
          .where((c) => c.id == _selectedTrendCategoryId)
          .firstOrNull;
      baselineBudget = selectedCat?.monthlyBudget ?? 0.0;
    }

    final hasBaseline = baselineBudget > 0;
    final maxVal = baselineBudget > maxSpendFromData
        ? baselineBudget
        : maxSpendFromData;
    final maxSpending = maxVal > 0 ? maxVal * 1.25 : 1.0;

    final spots = sortedMonths.asMap().entries.map((e) {
      final index = e.key;
      final month = e.value;
      final amount = _trendMonthlySpendings[month] ?? 0.0;
      return FlSpot(index.toDouble(), amount);
    }).toList();

    final avgSpend = _trendMonthlySpendings.values.isEmpty
        ? 0.0
        : _trendMonthlySpendings.values.reduce((a, b) => a + b) /
              _trendMonthlySpendings.values.length;

    final latestMonthSpend = sortedMonths.isNotEmpty
        ? (_trendMonthlySpendings[sortedMonths.last] ?? 0.0)
        : 0.0;
    final diffFromBudget = latestMonthSpend - baselineBudget;
    final isOverBudget = hasBaseline && diffFromBudget > 0;

    final accent = _accent(isDark);
    final surface = isDark ? AppColors.darkSurface : AppColors.white;
    final axisStyle = AppTypography.labelSmall.copyWith(
      color: _muted(isDark),
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
    );

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Monthly spending trends',
                  style: AppTypography.titleMedium.copyWith(
                    color: _text(isDark),
                  ),
                ),
              ),
              if (!_isYtd)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [3, 6, 12].map((m) {
                    final isSelected = _trendMonths == m;
                    return GestureDetector(
                      onTap: () => _onTrendMonthsChanged(m),
                      child: Container(
                        margin: const EdgeInsets.only(left: AppSpacing.xs),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? (isDark
                                    ? AppColors.darkSurfaceElevated
                                    : AppColors.emerald50)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${m}M',
                          style: AppTypography.labelMedium.copyWith(
                            color: isSelected ? accent : _secondary(isDark),
                            fontWeight: isSelected
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Controls & Baseline Indicator Row
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: AppBorderRadius.smallBorder,
                    border: Border.all(color: _hairline(isDark)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: _selectedTrendCategoryId,
                      isExpanded: true,
                      icon: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: _secondary(isDark),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text(
                            'All categories',
                            style: AppTypography.bodySmall,
                          ),
                        ),
                        ..._categories.map(
                          (c) => DropdownMenuItem<int?>(
                            value: c.id,
                            child: Text(
                              c.name,
                              style: AppTypography.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: _onTrendCategoryChanged,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasBaseline) ...[
                    _DashSwatch(color: _muted(isDark)),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Text(
                    hasBaseline
                        ? 'Cap: ${AppFormatters.compactCurrency(baselineBudget)}'
                        : 'No cap',
                    style: AppTypography.bodySmall.copyWith(
                      color: _secondary(isDark),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Average spend and variance
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Avg: ${AppFormatters.currency(avgSpend)}/mo',
                style: AppTypography.bodySmall.copyWith(
                  color: _secondary(isDark),
                ),
              ),
              if (hasBaseline && sortedMonths.isNotEmpty)
                Text(
                  isOverBudget
                      ? '+${AppFormatters.currency(diffFromBudget)} over budget'
                      : '${AppFormatters.currency(diffFromBudget.abs())} under budget',
                  style: AppTypography.bodySmall.copyWith(
                    color: isOverBudget ? AppColors.danger : _secondary(isDark),
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          SizedBox(
            height: 300,
            child: spots.isNotEmpty
                ? LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: sortedMonths.isNotEmpty
                          ? (sortedMonths.length - 1).toDouble()
                          : 1.0,
                      minY: 0,
                      maxY: maxSpending,
                      lineTouchData: LineTouchData(
                        touchTooltipData: LineTouchTooltipData(
                          tooltipRoundedRadius: 8,
                          getTooltipColor: (_) => isDark
                              ? AppColors.darkSurfaceElevated
                              : AppColors.gray900,
                          getTooltipItems: (touched) => touched
                              .map(
                                (s) => LineTooltipItem(
                                  AppFormatters.currency(s.y),
                                  AppTypography.labelMedium.copyWith(
                                    color: isDark
                                        ? AppColors.darkText
                                        : AppColors.white,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      extraLinesData: ExtraLinesData(
                        extraLinesOnTop: true,
                        horizontalLines: hasBaseline
                            ? [
                                HorizontalLine(
                                  y: baselineBudget,
                                  color: _muted(isDark),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                  label: HorizontalLineLabel(
                                    show: true,
                                    alignment: Alignment.topLeft,
                                    padding: const EdgeInsets.only(
                                      right: AppSpacing.xs,
                                      bottom: AppSpacing.xxs,
                                    ),
                                    style: axisStyle,
                                    labelResolver: (line) => 'Budget',
                                  ),
                                ),
                              ]
                            : [],
                      ),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: maxSpending > 0
                            ? (maxSpending / 4)
                            : 1,
                        getDrawingHorizontalLine: (value) =>
                            FlLine(color: _hairline(isDark), strokeWidth: 1),
                      ),
                      titlesData: FlTitlesData(
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 48,
                            getTitlesWidget: (value, meta) {
                              // maxY is padded, not a grid step; its label would crowd the top tick.
                              if (value == meta.max) return const SizedBox();
                              return Text(
                                AppFormatters.compactCurrency(value),
                                style: axisStyle,
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            interval: 1,
                            reservedSize: 28,
                            getTitlesWidget: (value, meta) {
                              if ((value - value.round()).abs() > 0.001) {
                                return const SizedBox();
                              }
                              final index = value.round();
                              if (index < 0 || index >= sortedMonths.length) {
                                return const SizedBox();
                              }
                              final m = sortedMonths[index];
                              final hasMultipleYears =
                                  sortedMonths
                                      .map((e) => e.split('-').first)
                                      .toSet()
                                      .length >
                                  1;
                              String label = m.length >= 7 ? m.substring(5) : m;
                              try {
                                final date = DateTime.parse('$m-01');
                                label = hasMultipleYears
                                    ? DateFormat("MMM ''yy").format(date)
                                    : DateFormat('MMM').format(date);
                              } catch (_) {}
                              final isLatest = index == sortedMonths.length - 1;
                              return SideTitleWidget(
                                axisSide: meta.axisSide,
                                child: Text(
                                  label,
                                  style: isLatest
                                      ? axisStyle.copyWith(
                                          color: _text(isDark),
                                          fontWeight: FontWeight.w500,
                                        )
                                      : axisStyle,
                                ),
                              );
                            },
                          ),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: true,
                          curveSmoothness: 0.25,
                          preventCurveOverShooting: true,
                          color: accent,
                          barWidth: 2,
                          isStrokeCapRound: true,
                          dotData: FlDotData(
                            show: true,
                            // Mark the latest month, plus any month over the cap.
                            checkToShowDot: (spot, barData) =>
                                spot.x == spots.last.x ||
                                (hasBaseline && spot.y > baselineBudget),
                            getDotPainter: (spot, percent, barData, index) {
                              final spotOverBudget =
                                  hasBaseline && spot.y > baselineBudget;
                              return FlDotCirclePainter(
                                radius: 4,
                                color: spotOverBudget
                                    ? AppColors.danger
                                    : accent,
                                strokeColor: surface,
                                strokeWidth: 2,
                              );
                            },
                          ),
                        ),
                      ],
                      borderData: FlBorderData(show: false),
                    ),
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Text(
                        'No spending logged for this selection',
                        style: AppTypography.bodySmall.copyWith(
                          color: _secondary(isDark),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpendingStatsGrid(bool isDark) {
    final sortedAmounts = _monthlySpendings.values.toList()..sort();
    final avgSpending = sortedAmounts.isEmpty
        ? 0.0
        : sortedAmounts.reduce((a, b) => a + b) / sortedAmounts.length;

    String highestMonth = '-';
    double highestAmount = 0.0;
    for (var e in _monthlySpendings.entries) {
      if (e.value > highestAmount) {
        highestAmount = e.value;
        highestMonth = e.key;
      }
    }

    return Row(
      children: [
        Expanded(child: _buildStatTile('Average monthly', avgSpending, isDark)),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: _buildStatTile(
            'Peak month ($highestMonth)',
            highestAmount,
            isDark,
          ),
        ),
      ],
    );
  }

  Widget _buildStatTile(String label, double amount, bool isDark) {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.bodySmall.copyWith(color: _secondary(isDark)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            AppFormatters.currency(amount),
            style: AppTypography.titleMedium.copyWith(color: _text(isDark)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Short dashed line, the legend key for the budget cap line in the chart.
class _DashSwatch extends StatelessWidget {
  final Color color;

  const _DashSwatch({required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 4, height: 1, color: color),
        const SizedBox(width: 2),
        Container(width: 4, height: 1, color: color),
        const SizedBox(width: 2),
        Container(width: 4, height: 1, color: color),
      ],
    );
  }
}
