part of '../backup_restore_screen.dart';

class CycleSettingsSection extends StatefulWidget {
  const CycleSettingsSection({super.key});

  @override
  State<CycleSettingsSection> createState() => _CycleSettingsSectionState();
}

class _CycleSettingsSectionState extends State<CycleSettingsSection> {
  int _accountsCount = 0;
  int _categoriesCount = 0;
  int _goalsCount = 0;
  int _transactionsCount = 0;
  int _salaryDay = 1;

  @override
  void initState() {
    super.initState();
    unawaited(_loadStats());
  }

  Future<void> _loadStats() async {
    try {
      final db = DatabaseHelper.instance;
      final accounts = await db.readAllAccounts();
      final categories = await db.readAllCategories();
      final goals = await db.readAllGoals();
      final transactions = await db.getTransactionHistory();
      final salaryDay = await db.getSalaryDay();

      if (mounted) {
        setState(() {
          _accountsCount = accounts.length;
          _categoriesCount = categories.length;
          _goalsCount = goals.length;
          _transactionsCount = transactions.length;
          _salaryDay = salaryDay;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionHeader('Financial & cycle preferences', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildSalaryPreferencesCard(isDark),
        const SizedBox(height: AppSpacing.xxxl),
        _buildSectionHeader('Storage & record count', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildStorageOverviewCard(isDark),
      ],
    );
  }

  String _getDaySuffix(int day) {
    if (day >= 11 && day <= 13) return 'th';
    switch (day % 10) {
      case 1:
        return 'st';
      case 2:
        return 'nd';
      case 3:
        return 'rd';
      default:
        return 'th';
    }
  }

  String _formatDayOrdinal(int day) {
    return '$day${_getDaySuffix(day)}';
  }

  Future<void> _updateSalaryDay(int newDay) async {
    final clamped = newDay.clamp(1, 31);
    await DatabaseHelper.instance.setSalaryDay(clamped);
    if (mounted) {
      setState(() {
        _salaryDay = clamped;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Salary payday set to ${_formatDayOrdinal(clamped)} of the month',
          ),
          backgroundColor: AppColors.emerald700,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // --- 2. SALARY & CYCLE PREFERENCES ---
  Widget _buildSalaryPreferencesCard(bool isDark) {
    final cycle = SalaryCycle.resolve(salaryDay: _salaryDay);
    final String? dayTag = _salaryDay == 1
        ? 'Default'
        : (_salaryDay == 31
              ? 'Month-end'
              : (_salaryDay >= 28 ? 'Near end' : null));

    return _settingsGroup(isDark, [
      _settingsRow(
        key: const Key('salary_day_tile'),
        icon: Icons.calendar_month_outlined,
        title: 'Day $_salaryDay of month',
        subtitle: 'Anchors budget cycles, countdowns, and goal savings pacing',
        value: dayTag,
        onTap: () => _showDayPickerBottomSheet(context, isDark),
        isDark: isDark,
      ),
      _settingsRow(
        icon: Icons.date_range_outlined,
        title: 'Current cycle',
        subtitle: cycle.cycleLabel,
        isDark: isDark,
      ),
      _settingsRow(
        icon: Icons.event_outlined,
        title: 'Next paycheck',
        subtitle: cycle.resetCountdownText,
        isDark: isDark,
      ),
      if (_salaryDay >= 29)
        _groupBlock(
          _mutedNote(
            'Auto-clamps to 28th/29th in Feb, 30th in 30-day months',
            isDark,
            icon: Icons.info_outline_rounded,
          ),
        ),
    ]);
  }

  void _showDayPickerBottomSheet(BuildContext context, bool isDark) {
    unawaited(
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
        ),
        builder: (sheetContext) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sheetHandle(isDark),
                  const SizedBox(height: AppSpacing.md),

                  // Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Select monthly payday',
                        style: AppTypography.titleLarge,
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: _textSecondary(isDark),
                        ),
                        onPressed: () => Navigator.pop(sheetContext),
                      ),
                    ],
                  ),
                  Text(
                    'Choose the day of the month when your salary or primary income arrives.',
                    style: AppTypography.bodySmall.copyWith(
                      color: _textSecondary(isDark),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // 7-column grid of days 1 to 31
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 31,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          crossAxisSpacing: AppSpacing.sm,
                          mainAxisSpacing: AppSpacing.sm,
                          childAspectRatio: 1.0,
                        ),
                    itemBuilder: (ctx, index) {
                      final day = index + 1;
                      final isSelected = day == _salaryDay;

                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: Key('payday_grid_day_$day'),
                          onTap: () {
                            unawaited(_updateSalaryDay(day));
                            Navigator.pop(sheetContext);
                          },
                          borderRadius: AppBorderRadius.smallBorder,
                          child: Ink(
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? (isDark
                                        ? AppColors.darkSurfaceElevated
                                        : AppColors.emerald50)
                                  : null,
                              borderRadius: AppBorderRadius.smallBorder,
                              border: Border.all(
                                color: isSelected
                                    ? _accent(isDark)
                                    : _hairline(isDark),
                              ),
                            ),
                            child: Center(
                              child: Text(
                                '$day',
                                style: AppTypography.bodyMedium.copyWith(
                                  fontWeight: isSelected
                                      ? FontWeight.w500
                                      : FontWeight.w400,
                                  color: isSelected
                                      ? _accent(isDark)
                                      : _textPrimary(isDark),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  _mutedNote(
                    'Days 29–31 automatically clamp to the last day of shorter months (e.g. Feb 28/29, Apr 30).',
                    isDark,
                    icon: Icons.info_outline_rounded,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --- 3. STORAGE OVERVIEW ---
  Widget _buildStorageOverviewCard(bool isDark) {
    return _settingsGroup(isDark, [
      _buildStorageStat(
        'Accounts',
        '$_accountsCount',
        Icons.account_balance_outlined,
        isDark,
      ),
      _buildStorageStat(
        'Budgets',
        '$_categoriesCount',
        Icons.pie_chart_outline_rounded,
        isDark,
      ),
      _buildStorageStat(
        'Goals',
        '$_goalsCount',
        Icons.savings_outlined,
        isDark,
      ),
      _buildStorageStat(
        'Transactions',
        '$_transactionsCount',
        Icons.receipt_long_outlined,
        isDark,
      ),
    ]);
  }

  Widget _buildStorageStat(
    String label,
    String count,
    IconData icon,
    bool isDark,
  ) {
    return _settingsRow(
      icon: icon,
      title: label,
      trailing: Text(
        count,
        style: AppTypography.bodyLarge.copyWith(
          fontWeight: FontWeight.w500,
          color: _textPrimary(isDark),
        ),
      ),
      isDark: isDark,
    );
  }
}
