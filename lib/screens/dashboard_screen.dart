import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/database_helper.dart';
import '../models/account_model.dart';
import '../models/category_model.dart';
import '../models/credit_card_model.dart';
import '../models/goal_model.dart';
import '../models/salary_cycle.dart';
import '../theme/theme_constants.dart';
import '../components/custom_card.dart';
import '../components/ledger_marks.dart';
import '../components/custom_input.dart';
import '../components/category_badge.dart';
import '../components/choice_picker_field.dart';
import '../components/app_dialogs.dart';
import '../models/tracked_sms_message.dart';
import '../services/sms_notification_service.dart';
import '../services/sms_tracker_service.dart';
import '../components/voice_transaction_staging_sheet.dart';
import '../components/walkthrough/walkthrough_keys.dart';
import 'accounts_screen.dart';

class DashboardScreen extends StatefulWidget {
  final void Function(int tabIndex, {int? subTabIndex})? onNavigateTab;

  const DashboardScreen({super.key, this.onNavigateTab});

  /// Tracks whether startup privacy mode has been synchronized for this app session.
  static bool _startupPrivacyInitialized = false;

  /// Resets the startup privacy initialization flag (useful for testing).
  @visibleForTesting
  static void resetStartupPrivacyFlag() {
    _startupPrivacyInitialized = false;
  }

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  List<Account> _accounts = [];
  Map<int, CreditCard> _creditCardsMap = {};
  Map<int, double> _accountLocksMap = {};
  List<Goal> _goals = [];
  List<Category> _categories = [];
  List<Map<String, dynamic>> _recentTransactions = [];

  double _totalBalance = 0.0;
  double _lockedAmount = 0.0;
  double _usableBalance = 0.0;
  double _totalBudgetLimit = 0.0;
  double _totalSpentThisMonth = 0.0;

  bool _isLoading = true;
  bool _isPrivate = false;
  bool _showAllAccounts = false;
  int _salaryDay = 1;
  DateTime _selectedDate = DateTime.now();
  List<TrackedSmsMessage> _pendingSmsMessages = [];
  StreamSubscription<void>? _openDraftsSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadAllData());
    DatabaseHelper.dataRevision.addListener(_onDataChanged);
    SmsTrackerService.instance.addListener(_onSmsDataChanged);
    unawaited(SmsTrackerService.instance.initialize());

    _openDraftsSub = SmsTrackerService.instance.onOpenDraftsRequested.listen((
      _,
    ) {
      if (mounted) {
        unawaited(_openSmsStagingSheet());
      }
    });
    SmsNotificationService.instance.onOpenDraftsSheet = () {
      if (mounted) {
        unawaited(_openSmsStagingSheet());
      }
    };
  }

  @override
  void dispose() {
    unawaited(_openDraftsSub?.cancel());
    SmsNotificationService.instance.onOpenDraftsSheet = null;
    WidgetsBinding.instance.removeObserver(this);
    DatabaseHelper.dataRevision.removeListener(_onDataChanged);
    SmsTrackerService.instance.removeListener(_onSmsDataChanged);
    super.dispose();
  }

  void _onSmsDataChanged() {
    if (mounted) {
      setState(() {
        _pendingSmsMessages = SmsTrackerService.instance.pendingSmsMessages;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.resumed) {
      unawaited(_handleLifecyclePrivacy());
    }
  }

  Future<void> _handleLifecyclePrivacy() async {
    final startInPrivacy = await DatabaseHelper.instance
        .getStartInPrivacyMode();
    if (startInPrivacy && !_isPrivate && mounted) {
      setState(() {
        _isPrivate = true;
      });
      await DatabaseHelper.instance.setPrivacyMode(true);
    }
  }

  void _onDataChanged() {
    if (mounted) {
      unawaited(_loadAllData());
    }
  }

  Future<void> _loadAllData() async {
    if (_accounts.isEmpty && _goals.isEmpty && _categories.isEmpty) {
      setState(() => _isLoading = true);
    }

    final db = DatabaseHelper.instance;
    if (!DashboardScreen._startupPrivacyInitialized) {
      DashboardScreen._startupPrivacyInitialized = true;
      await db.initStartupPrivacyMode();
    }
    final isPrivate = await db.getPrivacyMode();
    final salaryDay = await db.getSalaryDay();
    final cycle = SalaryCycle.resolve(salaryDay: salaryDay);
    final accountsData = await db.readAllAccounts();
    final creditCardsData = await db.readAllCreditCards();
    final Map<int, CreditCard> creditCardsMap = {
      for (final cc in creditCardsData) cc.accountId: cc,
    };
    final Map<int, double> accountLocksMap = {};
    for (var acc in accountsData) {
      if (!acc.isCreditCard && acc.id != null) {
        final locks = await db.getLocksForAccount(acc.id!);
        accountLocksMap[acc.id!] = locks.fold<double>(
          0.0,
          (sum, l) => sum + l.amount,
        );
      }
    }
    final locked = await db.getTotalLockedAmount();
    final usable = await db.calculateUsableBalance();
    final goalsData = await db.readAllGoals();
    final categoriesData = await db.readAllCategories();
    final transactionsData = await db.getTransactionHistory();

    double totalPhysical = 0;
    for (var acc in accountsData) {
      if (!acc.isCreditCard) {
        totalPhysical += acc.balance;
      }
    }

    final categorySpendingMap = await db.getMonthlySpendingByCategoryId(
      cycle: cycle,
    );
    double totalBudget = 0;
    double totalSpent = 0;
    for (var cat in categoriesData) {
      if (!cat.isExpense) continue;
      final budget = cat.monthlyBudget;
      final hasBudget = budget != null && budget > 0;
      if (hasBudget) {
        totalBudget += budget;
      }
      if (cat.id != null) {
        final spent = categorySpendingMap[cat.id!] ?? 0.0;
        if (hasBudget) {
          totalSpent += spent;
        }
      }
    }

    if (mounted) {
      setState(() {
        _accounts = accountsData;
        _creditCardsMap = creditCardsMap;
        _accountLocksMap = accountLocksMap;
        _goals = goalsData;
        _categories = categoriesData;
        _recentTransactions = transactionsData.take(5).toList();
        _totalBalance = totalPhysical;
        _lockedAmount = locked;
        _usableBalance = usable;
        _totalBudgetLimit = totalBudget;
        _totalSpentThisMonth = totalSpent;
        _isPrivate = isPrivate;
        _salaryDay = salaryDay;
        _pendingSmsMessages = SmsTrackerService.instance.pendingSmsMessages;
        _isLoading = false;
      });
    }
  }

  void _togglePrivacy() {
    final nextPrivate = !_isPrivate;
    setState(() {
      _isPrivate = nextPrivate;
    });
    unawaited(DatabaseHelper.instance.setPrivacyMode(nextPrivate));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.emerald700),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAllData,
      color: AppColors.emerald700,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = AppBreakpoints.isWideWidth(constraints.maxWidth);

          if (!isWide) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.xxxl,
              ),
              children: [
                // UNREVIEWED SMS TRANSACTIONS BANNER
                _buildSmsPendingBanner(isDark),

                // 1. HERO USABLE BALANCE CARD
                _buildHeroBalanceCard(isDark),
                const SizedBox(height: AppSpacing.md),

                // 2. QUICK ACTIONS BAR
                _buildQuickActions(isDark),
                const SizedBox(height: AppSpacing.xxxl),

                // 3. MONTHLY BUDGET PACE SNAPSHOT
                _buildBudgetSnapshotCard(isDark),
                const SizedBox(height: AppSpacing.xxxl),

                // 4. SINKING FUNDS / GOALS SNAPSHOT
                _buildGoalsSection(isDark),
                const SizedBox(height: AppSpacing.xxxl),

                // 5. ACCOUNTS OVERVIEW
                _buildAccountsSection(isDark),
                const SizedBox(height: AppSpacing.xxxl),

                // 6. RECENT TRANSACTIONS
                _buildRecentTransactionsSection(isDark),
              ],
            );
          }

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.xxl,
            ),
            children: [
              _buildSmsPendingBanner(isDark),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeroBalanceCard(isDark),
                        const SizedBox(height: AppSpacing.md),
                        _buildQuickActions(isDark),
                        const SizedBox(height: AppSpacing.xxl),
                        _buildBudgetSnapshotCard(isDark),
                      ],
                    ),
                  ),

                  const SizedBox(width: AppSpacing.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildGoalsSection(isDark),
                        const SizedBox(height: AppSpacing.xl),
                        _buildAccountsSection(isDark),
                        const SizedBox(height: AppSpacing.xl),
                        _buildRecentTransactionsSection(isDark),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // --- HERO: SAFE-TO-SPEND, SET AS A LEDGER SUM ---
  Widget _buildHeroBalanceCard(bool isDark) {
    final text = isDark ? AppColors.darkText : AppColors.gray900;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    final hairline = isDark ? AppColors.darkBorder : AppColors.gray200;

    return Container(
      key: WalkthroughKeys.balanceCardKey,
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.white,
        borderRadius: AppBorderRadius.largeBorder,
        border: Border.all(color: hairline),
        boxShadow: isDark ? null : const [AppShadows.subtle],
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Safe-to-spend',
                        style: AppTypography.bodyMedium.copyWith(
                          color: secondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Tooltip(
                      message: 'What is left in your accounts after goal locks. Budgets are tracked, not deducted.',
                      triggerMode: TooltipTriggerMode.tap,
                      child: Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: secondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: WalkthroughKeys.privacyToggleKey,
                icon: Icon(
                  _isPrivate
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: secondary,
                  size: 18,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: _togglePrivacy,
                tooltip: _isPrivate ? 'Show balance' : 'Hide balance',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    AppFormatters.currency(
                      _usableBalance,
                      isPrivate: _isPrivate,
                    ),
                    style: AppTypography.displayLarge.copyWith(
                      fontSize: 40,
                      height: 1.1,
                      letterSpacing: -0.8,
                      color: text,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                const DoubleRule(width: 40, color: AppColors.emerald600),
                const SizedBox(height: AppSpacing.xl),
                _buildLedgerLine(
                  'In your accounts',
                  AppFormatters.compactCurrency(
                    _totalBalance,
                    isPrivate: _isPrivate,
                  ),
                  isDark,
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildLedgerLine(
                  'Locked for goals',
                  '− ${AppFormatters.compactCurrency(_lockedAmount, isPrivate: _isPrivate)}',
                  isDark,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Divider(height: 1, color: hairline),
                ),
                _buildLedgerLine(
                  'Budget cap this cycle',
                  AppFormatters.compactCurrency(
                    _totalBudgetLimit,
                    isPrivate: _isPrivate,
                  ),
                  isDark,
                  muted: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerLine(
    String label,
    String amount,
    bool isDark, {
    bool muted = false,
  }) {
    final labelColor = muted
        ? (isDark ? AppColors.darkTextSecondary : AppColors.gray500)
        : (isDark ? AppColors.darkTextSecondary : AppColors.gray600);
    final amountColor = muted
        ? labelColor
        : (isDark ? AppColors.darkText : AppColors.gray900);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTypography.bodyMedium.copyWith(color: labelColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          amount,
          style: AppTypography.bodyMedium.copyWith(
            color: amountColor,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // --- QUICK ACTIONS: one primary, two quiet shortcuts ---
  Widget _buildQuickActions(bool isDark) {
    void openAccountsTab(int sub) {
      if (widget.onNavigateTab != null) {
        widget.onNavigateTab!(3, subTabIndex: sub);
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AccountsScreen(initialTabIndex: sub),
          ),
        );
      }
    }

    return Row(
      children: [
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            key: const Key('dashboard_log_transaction_action'),
            onPressed: () => _showTransactionSheet(context),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Log transaction'),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: OutlinedButton(
            key: const Key('dashboard_lock_goal_action'),
            onPressed: () => openAccountsTab(2),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            ),
            child: const Text('Goals'),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: OutlinedButton(
            key: const Key('dashboard_add_budget_action'),
            onPressed: () => openAccountsTab(1),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            ),
            child: const Text('Budgets'),
          ),
        ),
      ],
    );
  }

  // --- UNREVIEWED SMS DRAFTS BANNER ---
  Widget _buildSmsPendingBanner(bool isDark) {
    final validDraftsCount = _pendingSmsMessages
        .where((m) => m.draft != null)
        .length;
    if (validDraftsCount == 0) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.info.withValues(alpha: 0.15)
            : const Color(0xFFEFF6FF),
        borderRadius: AppBorderRadius.mediumBorder,
        border: Border.all(
          color: AppColors.info.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xs + 2),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.sms_outlined,
              color: AppColors.info,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$validDraftsCount Unreviewed SMS Transaction${validDraftsCount > 1 ? 's' : ''}',
                  style: AppTypography.labelMedium.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isDark
                        ? AppColors.darkText
                        : const Color(0xFF1E3A8A),
                  ),
                ),
                Text(
                  'Tap to review, edit details, and approve',
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.gray400 : const Color(0xFF3B82F6),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _openSmsStagingSheet,
            style: TextButton.styleFrom(
              backgroundColor: AppColors.info,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const RoundedRectangleBorder(
                borderRadius: AppBorderRadius.smallBorder,
              ),
            ),
            child: const Text(
              'Review',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openSmsStagingSheet() async {
    final draftsWithMessages = _pendingSmsMessages
        .where((m) => m.draft != null)
        .toList();
    if (draftsWithMessages.isEmpty) return;

    final drafts = draftsWithMessages.map((m) => m.draft!).toList();

    await VoiceTransactionStagingSheet.show(
      context,
      drafts: drafts,
      accounts: _accounts,
      categories: _categories,
      isPrivate: _isPrivate,
      onCommit: (approvedDrafts) async {
        for (final approved in approvedDrafts) {
          final matched = draftsWithMessages
              .where((m) => m.draft?.id == approved.id)
              .firstOrNull;
          if (matched != null) {
            await SmsTrackerService.instance.commitDraft(matched, approved);
          } else {
            await DatabaseHelper.instance.createTransaction(
              approved.toTransactionModel(),
            );
          }
        }
        await SmsTrackerService.instance.refreshPendingMessages();
        await _loadAllData();
      },
      onDiscardDraft: (discardedDraft) async {
        final matched = draftsWithMessages
            .where((m) => m.draft?.id == discardedDraft.id)
            .firstOrNull;
        if (matched != null) {
          await SmsTrackerService.instance.dismissMessage(matched.id);
        }
      },
      onDiscardAll: (discardedDrafts) async {
        for (final draft in discardedDrafts) {
          final matched = draftsWithMessages
              .where((m) => m.draft?.id == draft.id)
              .firstOrNull;
          if (matched != null) {
            await SmsTrackerService.instance.dismissMessage(matched.id);
          }
        }
      },
    );
  }

  // --- MONTHLY BUDGET SNAPSHOT ---
  Widget _buildBudgetSnapshotCard(bool isDark) {
    final remainingBudget = (_totalBudgetLimit - _totalSpentThisMonth).clamp(
      0.0,
      double.infinity,
    );
    final dynamicSlack = _usableBalance - remainingBudget;
    final isFullyFunded = dynamicSlack >= 0;
    final slackFormatted = AppFormatters.compactCurrency(
      dynamicSlack.abs(),
      isPrivate: _isPrivate,
    );
    final progress = _totalBudgetLimit > 0
        ? (_totalSpentThisMonth / _totalBudgetLimit)
        : 0.0;
    final cycle = SalaryCycle.resolve(salaryDay: _salaryDay);
    final daysLeft = cycle.daysLeftInCycle;
    final perDayLeft = daysLeft > 0 ? (remainingBudget / daysLeft) : 0.0;
    final cycleDays = cycle.nextCycleStart.difference(cycle.cycleStart).inDays;
    final timeFraction = cycleDays > 0
        ? ((cycleDays - daysLeft) / cycleDays).clamp(0.0, 1.0)
        : 0.0;
    final isOver = progress > 1.0;
    final isAhead = !isOver && progress > timeFraction + 0.05;

    final text = isDark ? AppColors.darkText : AppColors.gray900;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    final track = isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;
    final fill = isOver
        ? AppColors.danger
        : (isDark ? AppColors.emerald400 : AppColors.emerald700);

    return CustomCard(
      onTap: () {
        if (widget.onNavigateTab != null) {
          widget.onNavigateTab!(3, subTabIndex: 1);
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AccountsScreen(initialTabIndex: 1),
            ),
          );
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Monthly budget pace',
                  style: AppTypography.titleMedium.copyWith(color: text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: secondary),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Spent so far',
            style: AppTypography.bodySmall.copyWith(color: secondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                AppFormatters.currency(
                  _totalSpentThisMonth,
                  isPrivate: _isPrivate,
                ),
                style: AppTypography.headlineMedium.copyWith(
                  color: isOver ? AppColors.danger : text,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  'of ${AppFormatters.compactCurrency(_totalBudgetLimit, isPrivate: _isPrivate)}',
                  style: AppTypography.bodyMedium.copyWith(color: secondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Pace bar: spend against a tick for how far through the cycle we are.
          SizedBox(
            height: 16,
            child: LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 4,
                      height: 8,
                      child: ClipRRect(
                        borderRadius: AppBorderRadius.pillBorder,
                        child: LinearProgressIndicator(
                          value: progress.clamp(0.0, 1.0),
                          minHeight: 8,
                          backgroundColor: track,
                          valueColor: AlwaysStoppedAnimation<Color>(fill),
                        ),
                      ),
                    ),
                    Positioned(
                      left: (w * timeFraction - 1).clamp(0.0, w - 2),
                      top: 0,
                      bottom: 0,
                      width: 2,
                      child: Tooltip(
                        message:
                            'Today, day ${cycleDays - daysLeft} of $cycleDays',
                        child: ColoredBox(color: text),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${AppFormatters.compactCurrency(remainingBudget, isPrivate: _isPrivate)} left of ${AppFormatters.compactCurrency(_totalBudgetLimit, isPrivate: _isPrivate)}',
                  style: AppTypography.bodySmall.copyWith(
                    color: text,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                '$daysLeft days left · ${AppFormatters.compactCurrency(perDayLeft, isPrivate: _isPrivate)}/day',
                style: AppTypography.bodySmall.copyWith(color: secondary),
              ),
            ],
          ),
          if (isAhead) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Spending ahead of the cycle',
              style: AppTypography.bodySmall.copyWith(color: AppColors.warning),
            ),
          ],
          if (_totalBudgetLimit > 0) ...[
            const SizedBox(height: AppSpacing.lg),
            Divider(
              height: 1,
              color: isDark ? AppColors.darkBorder : AppColors.gray200,
            ),
            const SizedBox(height: AppSpacing.md),
            Tooltip(
              message: _isPrivate
                  ? (isFullyFunded
                        ? 'Usable cash covers your remaining cycle budget'
                        : 'Remaining cycle budget exceeds your usable cash')
                  : (isFullyFunded
                        ? 'Usable cash covers remaining budget with $slackFormatted slack'
                        : 'Remaining budget exceeds usable cash by $slackFormatted'),
              triggerMode: TooltipTriggerMode.tap,
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: isFullyFunded
                          ? AppColors.success
                          : AppColors.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Liquidity coverage',
                    style: AppTypography.bodySmall.copyWith(color: secondary),
                  ),
                  const Spacer(),
                  Flexible(
                    flex: 3,
                    child: Text(
                      _isPrivate
                          ? (isFullyFunded
                                ? 'Fully funded (••••)'
                                : 'Underfunded (••••)')
                          : (isFullyFunded
                                ? 'Fully funded, $slackFormatted spare'
                                : 'Short by $slackFormatted'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AppTypography.bodySmall.copyWith(
                        color: isFullyFunded ? text : AppColors.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // --- GOALS / PLANS SNAPSHOT ---
  Widget _buildGoalsSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Sinking Funds & Goals',
                style: AppTypography.titleLarge.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            TextButton(
              onPressed: () {
                if (widget.onNavigateTab != null) {
                  widget.onNavigateTab!(3, subTabIndex: 2);
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AccountsScreen(initialTabIndex: 2),
                    ),
                  );
                }
              },
              child: Text(
                'View All (${_goals.length})',
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.emerald600,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (_goals.isEmpty)
          CustomCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  children: [
                    Icon(
                      Icons.savings_outlined,
                      size: 32,
                      color: isDark ? AppColors.gray500 : AppColors.gray400,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'No sinking funds or goals planned yet',
                      style: AppTypography.bodyMedium.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SizedBox(
            height: 120,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _goals.length,
              separatorBuilder: (context, index) =>
                  const SizedBox(width: AppSpacing.md),
              itemBuilder: (context, index) {
                final goal = _goals[index];
                final goalProgress = goal.totalTarget > 0
                    ? (goal.currentSaved / goal.totalTarget)
                    : 0.0;
                return SizedBox(
                  width: 210,
                  child: CustomCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    onTap: () {
                      if (widget.onNavigateTab != null) {
                        widget.onNavigateTab!(3, subTabIndex: 2);
                      } else {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                const AccountsScreen(initialTabIndex: 2),
                          ),
                        );
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                goal.name,
                                style: AppTypography.titleMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${(goalProgress * 100).toStringAsFixed(0)}%',
                              style: AppTypography.labelSmall.copyWith(
                                fontWeight: FontWeight.bold,
                                color: AppColors.emerald600,
                              ),
                            ),
                          ],
                        ),
                        ClipRRect(
                          borderRadius: AppBorderRadius.pillBorder,
                          child: LinearProgressIndicator(
                            value: goalProgress.clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: isDark
                                ? AppColors.darkBorder
                                : AppColors.gray200,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.emerald600,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                goal.deadlineStatusText(),
                                style: AppTypography.labelSmall.copyWith(
                                  color: goal.isOverdue()
                                      ? AppColors.danger
                                      : (isDark
                                            ? AppColors.gray400
                                            : AppColors.gray600),
                                  fontSize: 10,
                                  fontWeight: goal.isOverdue()
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              '${AppFormatters.compactCurrency(goal.currentSaved, isPrivate: _isPrivate)} / ${AppFormatters.compactCurrency(goal.totalTarget, isPrivate: _isPrivate)}',
                              style: AppTypography.labelSmall.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  // --- ACCOUNTS SNAPSHOT ---
  Widget _buildAccountsSection(bool isDark) {
    final displayedAccounts = _showAllAccounts
        ? _accounts
        : _accounts.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Physical Accounts',
                style: AppTypography.titleLarge.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            TextButton(
              onPressed: () {
                if (widget.onNavigateTab != null) {
                  widget.onNavigateTab!(3, subTabIndex: 0);
                }
              },
              child: Text(
                'Manage (${_accounts.length})',
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.emerald600,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (_accounts.isEmpty)
          CustomCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'No accounts added yet. Tap + to add one.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
              ),
            ),
          )
        else ...[
          ...displayedAccounts.map((acc) => _buildAccountItem(acc, isDark)),
          if (_accounts.length > 3)
            Center(
              child: TextButton.icon(
                key: const Key('dashboard_accounts_toggle_show_all'),
                onPressed: () =>
                    setState(() => _showAllAccounts = !_showAllAccounts),
                icon: Icon(
                  _showAllAccounts
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: AppColors.emerald600,
                ),
                label: Text(
                  _showAllAccounts
                      ? 'Show Less'
                      : 'Show More (${_accounts.length - 3} more)',
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.emerald600,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildAccountItem(Account acc, bool isDark) {
    final isBank = acc.type == 'Bank';
    final isCC = acc.isCreditCard;
    final totalLocked = _accountLocksMap[acc.id] ?? 0.0;
    final usableBalance = (acc.balance - totalLocked).clamp(
      0.0,
      double.infinity,
    );

    return CustomCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      onTap: () {
        if (widget.onNavigateTab != null) {
          widget.onNavigateTab!(3, subTabIndex: 0);
        }
      },
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color:
                  (isCC
                          ? AppColors.purple
                          : (isBank ? AppColors.info : AppColors.emerald600))
                      .withValues(alpha: 0.12),
              borderRadius: AppBorderRadius.mediumBorder,
            ),
            child: Icon(
              isCC
                  ? Icons.credit_card_rounded
                  : (isBank
                        ? Icons.account_balance_rounded
                        : Icons.wallet_rounded),
              color: isCC
                  ? AppColors.purple
                  : (isBank ? AppColors.info : AppColors.emerald600),
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  acc.name,
                  style: AppTypography.titleMedium.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  isCC ? 'Credit Card (Liability)' : acc.type,
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                AppFormatters.currency(
                  isCC && acc.balance < 0 ? 0.0 : acc.balance,
                  isPrivate: _isPrivate,
                ),
                style: AppTypography.titleMedium.copyWith(
                  fontWeight: FontWeight.w700,
                  color: (isCC && acc.balance > 0)
                      ? AppColors.danger
                      : (isDark ? AppColors.darkText : AppColors.gray900),
                ),
              ),
              if (totalLocked > 0 && !isCC)
                Text(
                  '${AppFormatters.compactCurrency(usableBalance, isPrivate: _isPrivate)} usable',
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.emerald400 : AppColors.emerald600,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Text(
                  isCC ? 'Outstanding' : 'Balance',
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // --- RECENT TRANSACTIONS ---
  Widget _buildRecentTransactionsSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Recent Activity',
                style: AppTypography.titleLarge.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            TextButton(
              onPressed: () {
                if (widget.onNavigateTab != null) widget.onNavigateTab!(1);
              },
              child: Text(
                'Full History',
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.emerald600,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (_recentTransactions.isEmpty)
          CustomCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'No transactions logged yet',
                  style: AppTypography.bodyMedium.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
              ),
            ),
          )
        else
          ..._recentTransactions.map((tx) => _buildTransactionItem(tx, isDark)),
      ],
    );
  }

  Widget _buildTransactionItem(Map<String, dynamic> tx, bool isDark) {
    final date = DateTime.tryParse(tx['date']) ?? DateTime.now();
    final type = tx['type'] as String? ?? 'expense';
    final isIncome = type == 'income';
    final isTransfer = type == 'transfer';
    final categoryName = isTransfer
        ? 'Transfer'
        : tx['category_name'] ?? 'General';
    final accountName = tx['account_name'] ?? 'Account';
    final destinationAccountName = tx['destination_account_name'] as String?;
    final amount = (tx['amount'] as num?)?.toDouble() ?? 0.0;
    final note = tx['note'] as String?;
    final accountDescription = isTransfer && destinationAccountName != null
        ? '$accountName → $destinationAccountName'
        : accountName;
    final amountPrefix = isIncome
        ? '+'
        : isTransfer
        ? ''
        : '-';
    final amountColor = isIncome
        ? AppColors.emerald700
        : isTransfer
        ? (isDark ? AppColors.gray300 : AppColors.gray700)
        : AppColors.danger;

    return CustomCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          CategoryBadge(label: categoryName, iconOnly: true),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note != null && note.isNotEmpty ? note : categoryName,
                  style: AppTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  note != null && note.isNotEmpty
                      ? '$categoryName • $accountDescription • ${DateFormat('MMM dd').format(date)}'
                      : '$accountDescription • ${DateFormat('MMM dd').format(date)}',
                  style: AppTypography.labelSmall.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '$amountPrefix${AppFormatters.currency(amount, isPrivate: _isPrivate)}',
            style: AppTypography.titleMedium.copyWith(
              color: amountColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // --- LOG TRANSACTION BOTTOM SHEET ---
  void _showTransactionSheet(BuildContext context) {
    _selectedDate = DateTime.now();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    String selectedType = 'expense';
    int? selectedAccountId = _accounts.isNotEmpty ? _accounts.first.id : null;
    int? selectedDestinationAccountId = _accounts.length > 1
        ? _accounts[1].id
        : null;
    final expenseCategories = _categories.where((c) => c.isExpense).toList();
    final incomeCategories = _categories.where((c) => c.isIncome).toList();
    int? selectedCategoryId = expenseCategories.isNotEmpty
        ? expenseCategories.first.id
        : _categories.firstOrNull?.id;
    int? selectedGoalId = _goals.isNotEmpty ? _goals.first.id : null;

    final initialCc = selectedAccountId != null
        ? _creditCardsMap[selectedAccountId]
        : null;
    bool lockCcFunds = initialCc?.autoLock ?? true;
    final bankAccounts = _accounts.where((a) => !a.isCreditCard).toList();
    int? selectedLockBankAccountId =
        initialCc?.defaultLockAccountId ?? bankAccounts.firstOrNull?.id;

    unawaited(
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) {
          return StatefulBuilder(
            builder: (context, setStateSheet) {
              final availableCats = selectedType == 'income'
                  ? incomeCategories
                  : expenseCategories;
              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  left: AppSpacing.lg,
                  right: AppSpacing.lg,
                  top: AppSpacing.lg,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.gray700
                                : AppColors.gray300,
                            borderRadius: AppBorderRadius.pillBorder,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Log Transaction',
                            style: AppTypography.headlineMedium.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),

                      // Transaction Type Selector
                      AppChoicePickerField<String>(
                        label: 'Type',
                        sheetTitle: 'Select Transaction Type',
                        initialValue: selectedType,
                        items: const [
                          AppChoiceItem(
                            value: 'expense',
                            label: 'Expense',
                            icon: Icons.arrow_upward_rounded,
                            iconColor: AppColors.danger,
                          ),
                          AppChoiceItem(
                            value: 'income',
                            label: 'Income',
                            icon: Icons.arrow_downward_rounded,
                            iconColor: AppColors.success,
                          ),
                          AppChoiceItem(
                            value: 'transfer',
                            label: 'Transfer',
                            icon: Icons.swap_horiz_rounded,
                            iconColor: AppColors.info,
                          ),
                          AppChoiceItem(
                            value: 'goal_lock',
                            label: 'Goal Lock',
                            icon: Icons.savings_rounded,
                            iconColor: AppColors.purple,
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setStateSheet(() {
                              selectedType = val;
                              if (val != 'expense') {
                                final acc = _accounts
                                    .where((a) => a.id == selectedAccountId)
                                    .firstOrNull;
                                if (acc?.isCreditCard == true) {
                                  selectedAccountId =
                                      bankAccounts.firstOrNull?.id;
                                }
                              }
                              if (val == 'income') {
                                if (!incomeCategories.any(
                                  (c) => c.id == selectedCategoryId,
                                )) {
                                  selectedCategoryId =
                                      incomeCategories.firstOrNull?.id;
                                }
                              } else if (val == 'expense') {
                                if (!expenseCategories.any(
                                  (c) => c.id == selectedCategoryId,
                                )) {
                                  selectedCategoryId =
                                      expenseCategories.firstOrNull?.id;
                                }
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Amount input
                      CustomInputField(
                        controller: amountController,
                        label: 'Amount',
                        hint: '0.00',
                        prefixText: '₹ ',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Category Selector (expense & income)
                      if (selectedType != 'transfer' &&
                          selectedType != 'goal_lock') ...[
                        AppChoicePickerField<int>(
                          key: ValueKey(
                            'tx_cat_dropdown_${selectedType}_$selectedCategoryId',
                          ),
                          label: 'Category',
                          sheetTitle: 'Select Category',
                          initialValue:
                              availableCats.any(
                                (c) => c.id == selectedCategoryId,
                              )
                              ? selectedCategoryId
                              : availableCats.firstOrNull?.id,
                          items: availableCats.map((cat) {
                            final style = CategoryStyle.getStyle(cat.name);
                            return AppChoiceItem<int>(
                              value: cat.id!,
                              label: cat.name,
                              icon: style.icon,
                              iconColor: style.color,
                            );
                          }).toList(),
                          selectedWidgetBuilder: (context, item) {
                            if (item == null) {
                              return Text(
                                'Select category',
                                style: AppTypography.bodyMedium.copyWith(
                                  color: isDark
                                      ? AppColors.gray500
                                      : AppColors.gray400,
                                ),
                              );
                            }
                            return Row(
                              children: [
                                CategoryBadge(
                                  label: item.label,
                                  showIcon: true,
                                ),
                              ],
                            );
                          },
                          onChanged: (val) =>
                              setStateSheet(() => selectedCategoryId = val),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      // Goal Selector (goal_lock only)
                      if (selectedType == 'goal_lock') ...[
                        if (_goals.isEmpty)
                          Text(
                            'No goals available. Create a goal first.',
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.danger,
                            ),
                          )
                        else
                          AppChoicePickerField<int>(
                            label: 'Goal',
                            sheetTitle: 'Select Goal',
                            initialValue: selectedGoalId,
                            items: _goals
                                .map(
                                  (goal) => AppChoiceItem<int>(
                                    value: goal.id!,
                                    label: goal.name,
                                    subtitle:
                                        '₹${goal.currentSaved.toStringAsFixed(0)} / ₹${goal.totalTarget.toStringAsFixed(0)}',
                                    icon: Icons.savings_rounded,
                                    iconColor: AppColors.purple,
                                  ),
                                )
                                .toList(),
                            onChanged: (val) =>
                                setStateSheet(() => selectedGoalId = val),
                          ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      // Account Selector
                      Builder(
                        builder: (context) {
                          final eligibleAccounts = selectedType == 'expense'
                              ? _accounts
                              : bankAccounts;
                          final currentAccId =
                              eligibleAccounts.any(
                                (a) => a.id == selectedAccountId,
                              )
                              ? selectedAccountId
                              : eligibleAccounts.firstOrNull?.id;
                          selectedAccountId = currentAccId;

                          return AppChoicePickerField<int>(
                            label: selectedType == 'income'
                                ? 'To Account'
                                : 'From Account',
                            sheetTitle: selectedType == 'income'
                                ? 'Select Destination Account'
                                : 'Select Source Account',
                            initialValue: selectedAccountId,
                            items: eligibleAccounts.map((acc) {
                              final balanceText = acc.isCreditCard
                                  ? 'Due: ₹${(acc.balance < 0 ? 0.0 : acc.balance).toStringAsFixed(0)}'
                                  : '₹${acc.balance.toStringAsFixed(0)}';
                              return AppChoiceItem<int>(
                                value: acc.id!,
                                label: acc.name,
                                subtitle: balanceText,
                                icon: acc.isCreditCard
                                    ? Icons.credit_card_rounded
                                    : Icons.account_balance_wallet_rounded,
                                iconColor: acc.isCreditCard
                                    ? AppColors.purple
                                    : AppColors.emerald600,
                              );
                            }).toList(),
                            selectedWidgetBuilder: (context, item) {
                              if (item == null) {
                                return Text(
                                  'Select account',
                                  style: AppTypography.bodyMedium.copyWith(
                                    color: isDark
                                        ? AppColors.gray500
                                        : AppColors.gray400,
                                  ),
                                );
                              }
                              return Row(
                                children: [
                                  if (item.icon != null) ...[
                                    Icon(
                                      item.icon,
                                      size: 18,
                                      color:
                                          item.iconColor ??
                                          AppColors.emerald600,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                  ],
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      style: AppTypography.bodyLarge.copyWith(
                                        color: isDark
                                            ? AppColors.darkText
                                            : AppColors.gray900,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (item.subtitle != null) ...[
                                    const SizedBox(width: AppSpacing.sm),
                                    Text(
                                      item.subtitle!,
                                      style: AppTypography.labelSmall.copyWith(
                                        color: isDark
                                            ? AppColors.gray400
                                            : AppColors.gray500,
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                            onChanged: (val) {
                              setStateSheet(() {
                                selectedAccountId = val;
                                if (val != null) {
                                  final cc = _creditCardsMap[val];
                                  if (cc != null) {
                                    lockCcFunds = cc.autoLock;
                                    if (cc.defaultLockAccountId != null &&
                                        bankAccounts.any(
                                          (b) =>
                                              b.id == cc.defaultLockAccountId,
                                        )) {
                                      selectedLockBankAccountId =
                                          cc.defaultLockAccountId;
                                    } else if (selectedLockBankAccountId ==
                                            null ||
                                        !bankAccounts.any(
                                          (b) =>
                                              b.id == selectedLockBankAccountId,
                                        )) {
                                      selectedLockBankAccountId =
                                          bankAccounts.firstOrNull?.id;
                                    }
                                  }
                                }
                              });
                            },
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Credit Card Fund Lock Section (for CC expense)
                      if (selectedType == 'expense' &&
                          _accounts
                                  .where((a) => a.id == selectedAccountId)
                                  .firstOrNull
                                  ?.isCreditCard ==
                              true) ...[
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.purple.withValues(alpha: 0.12)
                                : AppColors.purple.withValues(alpha: 0.06),
                            borderRadius: AppBorderRadius.mediumBorder,
                            border: Border.all(
                              color: AppColors.purple.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Lock Funds in Bank Account',
                                  style: AppTypography.labelMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  'Reserve cash to pay this credit card bill',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: isDark
                                        ? AppColors.gray400
                                        : AppColors.gray600,
                                  ),
                                ),
                                value: lockCcFunds,
                                activeThumbColor: AppColors.purple,
                                onChanged: (val) {
                                  setStateSheet(() => lockCcFunds = val);
                                },
                              ),
                              if (lockCcFunds) ...[
                                const SizedBox(height: AppSpacing.xs),
                                AppChoicePickerField<int>(
                                  label: 'Reserve From Account',
                                  sheetTitle: 'Select Account to Reserve From',
                                  initialValue:
                                      bankAccounts.any(
                                        (b) =>
                                            b.id == selectedLockBankAccountId,
                                      )
                                      ? selectedLockBankAccountId
                                      : bankAccounts.firstOrNull?.id,
                                  items: bankAccounts
                                      .map(
                                        (acc) => AppChoiceItem<int>(
                                          value: acc.id!,
                                          label: acc.name,
                                          subtitle:
                                              '₹${acc.balance.toStringAsFixed(0)}',
                                          icon: Icons
                                              .account_balance_wallet_rounded,
                                          iconColor: AppColors.emerald600,
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (val) {
                                    setStateSheet(
                                      () => selectedLockBankAccountId = val,
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      if (selectedType == 'transfer') ...[
                        Builder(
                          builder: (context) {
                            final eligibleDestinations = bankAccounts
                                .where((acc) => acc.id != selectedAccountId)
                                .toList();
                            final currentDestId =
                                eligibleDestinations.any(
                                  (a) => a.id == selectedDestinationAccountId,
                                )
                                ? selectedDestinationAccountId
                                : eligibleDestinations.firstOrNull?.id;
                            selectedDestinationAccountId = currentDestId;

                            return AppChoicePickerField<int>(
                              label: 'To Account',
                              sheetTitle: 'Select Destination Account',
                              initialValue: selectedDestinationAccountId,
                              items: eligibleDestinations
                                  .map(
                                    (acc) => AppChoiceItem<int>(
                                      value: acc.id!,
                                      label: acc.name,
                                      subtitle:
                                          '₹${acc.balance.toStringAsFixed(0)}',
                                      icon:
                                          Icons.account_balance_wallet_rounded,
                                      iconColor: AppColors.emerald600,
                                    ),
                                  )
                                  .toList(),
                              selectedWidgetBuilder: (context, item) {
                                if (item == null) {
                                  return Text(
                                    'Select account',
                                    style: AppTypography.bodyMedium.copyWith(
                                      color: isDark
                                          ? AppColors.gray500
                                          : AppColors.gray400,
                                    ),
                                  );
                                }
                                return Row(
                                  children: [
                                    if (item.icon != null) ...[
                                      Icon(
                                        item.icon,
                                        size: 18,
                                        color:
                                            item.iconColor ??
                                            AppColors.emerald600,
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                    ],
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        style: AppTypography.bodyLarge.copyWith(
                                          color: isDark
                                              ? AppColors.darkText
                                              : AppColors.gray900,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (item.subtitle != null) ...[
                                      const SizedBox(width: AppSpacing.sm),
                                      Text(
                                        item.subtitle!,
                                        style: AppTypography.labelSmall
                                            .copyWith(
                                              color: isDark
                                                  ? AppColors.gray400
                                                  : AppColors.gray500,
                                            ),
                                      ),
                                    ],
                                  ],
                                );
                              },
                              onChanged: (val) => setStateSheet(
                                () => selectedDestinationAccountId = val,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      // Note Input
                      CustomInputField(
                        controller: noteController,
                        label: 'Note (Optional)',
                        hint: 'e.g. Weekly grocery shopping',
                        prefixIcon: Icons.notes_rounded,
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Date Selector
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        title: Text(
                          'Date',
                          style: AppTypography.labelSmall.copyWith(
                            color: isDark
                                ? AppColors.gray400
                                : AppColors.gray600,
                          ),
                        ),
                        subtitle: Text(
                          DateFormat('EEEE, MMM dd, yyyy')
                              .format(_selectedDate),
                          style: AppTypography.bodyLarge.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.calendar_month_rounded,
                          color: AppColors.emerald700,
                        ),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _selectedDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2101),
                          );
                          if (picked != null) {
                            final now = DateTime.now();
                            setStateSheet(
                              () => _selectedDate = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                now.hour,
                                now.minute,
                                now.second,
                                now.millisecond,
                              ),
                            );
                          }
                        },
                        shape: RoundedRectangleBorder(
                          borderRadius: AppBorderRadius.mediumBorder,
                          side: BorderSide(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.gray300,
                          ),
                        ),
                        tileColor: isDark
                            ? AppColors.darkSurface
                            : AppColors.gray50,
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      // Submit Button
                      SizedBox(
                        width: double.infinity,
                        height: AppComponentSizes.buttonHeightLarge,
                        child: ElevatedButton(
                          onPressed: () async {
                            if (amountController.text.isEmpty ||
                                selectedAccountId == null) {
                              await AppDialogs.showWarning(
                                ctx,
                                message: 'Select an account and amount.',
                              );
                              return;
                            }
                            final amount =
                                double.tryParse(amountController.text) ?? 0.0;
                            if (amount <= 0) {
                              await AppDialogs.showWarning(
                                ctx,
                                message: 'Enter an amount greater than zero.',
                              );
                              return;
                            }

                            try {
                              if (selectedType == 'income') {
                                await DatabaseHelper.instance
                                    .createIncomeTransaction(
                                      accountId: selectedAccountId!,
                                      amount: amount,
                                      date: _selectedDate.toIso8601String(),
                                      note: noteController.text.trim(),
                                      categoryId: selectedCategoryId,
                                    );
                              } else if (selectedType == 'transfer') {
                                if (selectedDestinationAccountId == null) {
                                  throw ArgumentError(
                                    'Select a destination account.',
                                  );
                                }
                                final sourceAcc = _accounts.firstWhere(
                                  (acc) => acc.id == selectedAccountId,
                                  orElse: () =>
                                      throw ArgumentError('Select an account.'),
                                );
                                if (sourceAcc.type != 'Credit Card' &&
                                    amount > sourceAcc.balance) {
                                  throw ArgumentError(
                                    'Transfer amount cannot exceed source account balance (₹${sourceAcc.balance.toStringAsFixed(0)} available).',
                                  );
                                }
                                await DatabaseHelper.instance
                                    .createTransferTransaction(
                                      sourceAccountId: selectedAccountId!,
                                      destinationAccountId:
                                          selectedDestinationAccountId!,
                                      amount: amount,
                                      date: _selectedDate.toIso8601String(),
                                      note: noteController.text.trim(),
                                    );
                              } else if (selectedType == 'goal_lock') {
                                if (selectedGoalId == null) {
                                  throw ArgumentError('Select a goal.');
                                }
                                final account = _accounts.firstWhere(
                                  (acc) => acc.id == selectedAccountId,
                                  orElse: () =>
                                      throw ArgumentError('Select an account.'),
                                );
                                if (amount > account.balance) {
                                  throw ArgumentError(
                                    'Lock amount cannot exceed account balance (₹${account.balance.toStringAsFixed(0)}).',
                                  );
                                }
                                await DatabaseHelper.instance
                                    .createGoalLockTransaction(
                                      goalId: selectedGoalId!,
                                      accountId: selectedAccountId!,
                                      amount: amount,
                                      date: _selectedDate.toIso8601String(),
                                      note: noteController.text.trim(),
                                    );
                              } else {
                                if (selectedCategoryId == null) {
                                  throw ArgumentError('Select a category.');
                                }
                                final currentSelectedAcc = _accounts
                                    .where((a) => a.id == selectedAccountId)
                                    .firstOrNull;
                                if (currentSelectedAcc?.isCreditCard == true) {
                                  final cc = _creditCardsMap[selectedAccountId];
                                  final availableCredit =
                                      (cc?.creditLimit ?? 0) -
                                      currentSelectedAcc!.balance;
                                  if (amount > availableCredit) {
                                    throw ArgumentError(
                                      'Transaction amount exceeds available credit limit (₹${availableCredit.toStringAsFixed(0)} available).',
                                    );
                                  }
                                  if (lockCcFunds &&
                                      selectedLockBankAccountId == null) {
                                    throw ArgumentError(
                                      'Please select a bank account to lock funds in.',
                                    );
                                  }
                                  await DatabaseHelper.instance
                                      .createCreditCardExpenseTransaction(
                                        ccAccountId: selectedAccountId!,
                                        categoryId: selectedCategoryId!,
                                        amount: amount,
                                        date: _selectedDate.toIso8601String(),
                                        note: noteController.text.trim(),
                                        lockBankAccountId: lockCcFunds
                                            ? selectedLockBankAccountId
                                            : null,
                                      );
                                } else {
                                  if (amount >
                                      (currentSelectedAcc?.balance ?? 0)) {
                                    throw ArgumentError(
                                      'Expense amount cannot exceed account balance (₹${(currentSelectedAcc?.balance ?? 0).toStringAsFixed(0)} available).',
                                    );
                                  }
                                  await DatabaseHelper.instance
                                      .createExpenseTransaction(
                                        accountId: selectedAccountId!,
                                        categoryId: selectedCategoryId!,
                                        amount: amount,
                                        date: _selectedDate.toIso8601String(),
                                        note: noteController.text.trim(),
                                      );
                                }
                              }
                            } catch (error) {
                              if (ctx.mounted) {
                                await AppDialogs.showWarning(
                                  ctx,
                                  message: error.toString(),
                                );
                              }
                              return;
                            }

                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                            }
                            unawaited(_loadAllData());
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.emerald700,
                            foregroundColor: Colors.white,
                            shape: const RoundedRectangleBorder(
                              borderRadius: AppBorderRadius.mediumBorder,
                            ),
                          ),
                          child: Text(
                            selectedType == 'income'
                                ? 'Save Income'
                                : selectedType == 'transfer'
                                ? 'Save Transfer'
                                : 'Save Expense',
                            style: AppTypography.labelLarge,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
