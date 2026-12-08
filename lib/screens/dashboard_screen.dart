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
                  'Locked funds',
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

    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;

    return CustomCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Row(
        children: [
          Icon(Icons.sms_outlined, color: secondary, size: 20),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$validDraftsCount unreviewed SMS transaction${validDraftsCount > 1 ? 's' : ''}',
                  style: AppTypography.labelLarge.copyWith(
                    color: isDark ? AppColors.darkText : AppColors.gray900,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Tap to review, edit details, and approve',
                  style: AppTypography.bodySmall.copyWith(color: secondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          OutlinedButton(
            onPressed: _openSmsStagingSheet,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 36),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Review'),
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

  // Section header: title in primary text, quiet trailing link.
  Widget _buildSectionHeader(
    String title,
    String linkLabel,
    VoidCallback onPressed,
    bool isDark,
  ) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: AppTypography.titleMedium.copyWith(
              color: isDark ? AppColors.darkText : AppColors.gray900,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: isDark
                ? AppColors.darkTextSecondary
                : AppColors.gray600,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: AppTypography.labelLarge.copyWith(
              fontWeight: FontWeight.w400,
            ),
          ),
          child: Text(linkLabel),
        ),
      ],
    );
  }

  Widget _buildEmptyCard(String message, IconData? icon, bool isDark) {
    final muted = isDark ? AppColors.darkTextSecondary : AppColors.gray500;
    return CustomCard(
      child: Center(
        child: Column(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 32, color: muted),
              const SizedBox(height: AppSpacing.sm),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: isDark ? AppColors.darkTextSecondary : AppColors.gray600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- GOALS / PLANS SNAPSHOT ---
  Widget _buildGoalsSection(bool isDark) {
    final text = isDark ? AppColors.darkText : AppColors.gray900;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          'Sinking funds & goals',
          'View all (${_goals.length})',
          () {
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
          isDark,
        ),
        const SizedBox(height: AppSpacing.md),
        if (_goals.isEmpty)
          _buildEmptyCard(
            'No sinking funds or goals planned yet',
            Icons.savings_outlined,
            isDark,
          )
        else
          SizedBox(
            height: 128,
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
                  width: 220,
                  child: CustomCard(
                    padding: const EdgeInsets.all(AppSpacing.lg),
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
                      children: [
                        // Title takes the free space, wrapping to two lines.
                        Expanded(
                          child: Text(
                            goal.name,
                            style: AppTypography.labelLarge.copyWith(
                              color: text,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${AppFormatters.compactCurrency(goal.currentSaved, isPrivate: _isPrivate)} of ${AppFormatters.compactCurrency(goal.totalTarget, isPrivate: _isPrivate)}',
                                style: AppTypography.bodySmall.copyWith(
                                  color: secondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              '${(goalProgress * 100).toStringAsFixed(0)}%',
                              style: AppTypography.bodySmall.copyWith(
                                color: text,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ClipRRect(
                          borderRadius: AppBorderRadius.pillBorder,
                          child: LinearProgressIndicator(
                            value: goalProgress.clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: isDark
                                ? AppColors.darkSurfaceElevated
                                : AppColors.gray100,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              isDark
                                  ? AppColors.emerald400
                                  : AppColors.emerald700,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          goal.deadlineStatusText(),
                          style: AppTypography.bodySmall.copyWith(
                            color: goal.isOverdue()
                                ? AppColors.danger
                                : (isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.gray500),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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

    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          'Physical accounts',
          'Manage (${_accounts.length})',
          () {
            if (widget.onNavigateTab != null) {
              widget.onNavigateTab!(3, subTabIndex: 0);
            }
          },
          isDark,
        ),
        const SizedBox(height: AppSpacing.md),
        if (_accounts.isEmpty)
          _buildEmptyCard(
            'No accounts added yet. Tap + to add one.',
            null,
            isDark,
          )
        else ...[
          _buildListCard(
            displayedAccounts
                .map((acc) => _buildAccountItem(acc, isDark))
                .toList(),
            isDark,
          ),
          if (_accounts.length > 3) ...[
            const SizedBox(height: AppSpacing.xs),
            Center(
              child: TextButton.icon(
                key: const Key('dashboard_accounts_toggle_show_all'),
                onPressed: () =>
                    setState(() => _showAllAccounts = !_showAllAccounts),
                style: TextButton.styleFrom(foregroundColor: secondary),
                icon: Icon(
                  _showAllAccounts
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                ),
                label: Text(
                  _showAllAccounts
                      ? 'Show less'
                      : 'Show ${_accounts.length - 3} more',
                  style: AppTypography.labelLarge.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  // One card holding ledger rows split by hairlines.
  Widget _buildListCard(List<Widget> rows, bool isDark) {
    final hairline = isDark ? AppColors.darkBorder : AppColors.gray200;
    return CustomCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: AppBorderRadius.largeBorder,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: AppSpacing.lg,
                    endIndent: AppSpacing.lg,
                    color: hairline,
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatar(IconData icon, bool isDark) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray100,
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: 18,
        color: isDark ? AppColors.darkTextSecondary : AppColors.gray600,
      ),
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

    final text = isDark ? AppColors.darkText : AppColors.gray900;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;

    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: () {
        if (widget.onNavigateTab != null) {
          widget.onNavigateTab!(3, subTabIndex: 0);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            _buildAvatar(
              isCC
                  ? Icons.credit_card_outlined
                  : (isBank
                        ? Icons.account_balance_outlined
                        : Icons.wallet_outlined),
              isDark,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    acc.name,
                    style: AppTypography.bodyMedium.copyWith(
                      color: text,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    isCC ? 'Credit card (liability)' : acc.type,
                    style: AppTypography.bodySmall.copyWith(color: secondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  AppFormatters.currency(
                    isCC && acc.balance < 0 ? 0.0 : acc.balance,
                    isPrivate: _isPrivate,
                  ),
                  style: AppTypography.bodyMedium.copyWith(
                    color: text,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  totalLocked > 0 && !isCC
                      ? '${AppFormatters.compactCurrency(usableBalance, isPrivate: _isPrivate)} usable'
                      : (isCC ? 'Outstanding' : 'Balance'),
                  style: AppTypography.bodySmall.copyWith(color: secondary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- RECENT TRANSACTIONS ---
  Widget _buildRecentTransactionsSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Recent activity', 'Full history', () {
          if (widget.onNavigateTab != null) widget.onNavigateTab!(1);
        }, isDark),
        const SizedBox(height: AppSpacing.md),
        if (_recentTransactions.isEmpty)
          _buildEmptyCard('No transactions logged yet', null, isDark)
        else
          _buildListCard(
            _recentTransactions
                .map((tx) => _buildTransactionItem(tx, isDark))
                .toList(),
            isDark,
          ),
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
    final text = isDark ? AppColors.darkText : AppColors.gray900;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    final amountPrefix = isIncome
        ? '+'
        : isTransfer
        ? ''
        : '−';
    final amountColor = isIncome
        ? AppColors.success
        : isTransfer
        ? secondary
        : text;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          CategoryBadge(label: categoryName, iconOnly: true),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note != null && note.isNotEmpty ? note : categoryName,
                  style: AppTypography.bodyMedium.copyWith(
                    color: text,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  note != null && note.isNotEmpty
                      ? '$categoryName · $accountDescription · ${DateFormat('MMM dd').format(date)}'
                      : '$accountDescription · ${DateFormat('MMM dd').format(date)}',
                  style: AppTypography.bodySmall.copyWith(color: secondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            '$amountPrefix${AppFormatters.currency(amount, isPrivate: _isPrivate)}',
            style: AppTypography.bodyMedium.copyWith(
              color: amountColor,
              fontWeight: FontWeight.w500,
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
          borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
        ),
        builder: (ctx) {
          return StatefulBuilder(
            builder: (context, setStateSheet) {
              final availableCats = selectedType == 'income'
                  ? incomeCategories
                  : expenseCategories;
              final sheetText = isDark ? AppColors.darkText : AppColors.gray900;
              final sheetSecondary = isDark
                  ? AppColors.darkTextSecondary
                  : AppColors.gray600;
              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  left: AppSpacing.xxl,
                  right: AppSpacing.xxl,
                  top: AppSpacing.sm,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.gray700
                                : AppColors.gray300,
                            borderRadius: AppBorderRadius.pillBorder,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Log transaction',
                            style: AppTypography.titleLarge.copyWith(
                              color: sheetText,
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: sheetSecondary,
                            ),
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Transaction Type Selector
                      AppChoicePickerField<String>(
                        label: 'Type',
                        sheetTitle: 'Select transaction type',
                        initialValue: selectedType,
                        items: const [
                          AppChoiceItem(
                            value: 'expense',
                            label: 'Expense',
                            icon: Icons.arrow_upward_rounded,
                          ),
                          AppChoiceItem(
                            value: 'income',
                            label: 'Income',
                            icon: Icons.arrow_downward_rounded,
                          ),
                          AppChoiceItem(
                            value: 'transfer',
                            label: 'Transfer',
                            icon: Icons.swap_horiz_rounded,
                          ),
                          AppChoiceItem(
                            value: 'goal_lock',
                            label: 'Goal lock',
                            icon: Icons.savings_rounded,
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
                      const SizedBox(height: AppSpacing.lg),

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
                      const SizedBox(height: AppSpacing.lg),

                      // Category Selector (expense & income)
                      if (selectedType != 'transfer' &&
                          selectedType != 'goal_lock') ...[
                        AppChoicePickerField<int>(
                          key: ValueKey(
                            'tx_cat_dropdown_${selectedType}_$selectedCategoryId',
                          ),
                          label: 'Category',
                          sheetTitle: 'Select category',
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
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      // Goal Selector (goal_lock only)
                      if (selectedType == 'goal_lock') ...[
                        if (_goals.isEmpty)
                          Text(
                            'No goals available. Create a goal first.',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.danger,
                            ),
                          )
                        else
                          AppChoicePickerField<int>(
                            label: 'Goal',
                            sheetTitle: 'Select goal',
                            initialValue: selectedGoalId,
                            items: _goals
                                .map(
                                  (goal) => AppChoiceItem<int>(
                                    value: goal.id!,
                                    label: goal.name,
                                    subtitle:
                                        '${AppFormatters.currency(goal.currentSaved, hideDecimals: true)} / ${AppFormatters.currency(goal.totalTarget, hideDecimals: true)}',
                                    icon: Icons.savings_rounded,
                                  ),
                                )
                                .toList(),
                            onChanged: (val) =>
                                setStateSheet(() => selectedGoalId = val),
                          ),
                        const SizedBox(height: AppSpacing.lg),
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
                                ? 'To account'
                                : 'From account',
                            sheetTitle: selectedType == 'income'
                                ? 'Select destination account'
                                : 'Select source account',
                            initialValue: selectedAccountId,
                            items: eligibleAccounts.map((acc) {
                              final balanceText = acc.isCreditCard
                                  ? 'Due: ${AppFormatters.currency((acc.balance < 0 ? 0.0 : acc.balance), hideDecimals: true)}'
                                  : AppFormatters.currency(
                                      acc.balance,
                                      hideDecimals: true,
                                    );
                              return AppChoiceItem<int>(
                                value: acc.id!,
                                label: acc.name,
                                subtitle: balanceText,
                                icon: acc.isCreditCard
                                    ? Icons.credit_card_rounded
                                    : Icons.account_balance_wallet_rounded,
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
                                      color: sheetSecondary,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                  ],
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      style: AppTypography.bodyLarge.copyWith(
                                        color: sheetText,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (item.subtitle != null) ...[
                                    const SizedBox(width: AppSpacing.sm),
                                    Text(
                                      item.subtitle!,
                                      style: AppTypography.bodySmall.copyWith(
                                        color: sheetSecondary,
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
                      const SizedBox(height: AppSpacing.lg),

                      // Credit Card Fund Lock Section (for CC expense)
                      if (selectedType == 'expense' &&
                          _accounts
                                  .where((a) => a.id == selectedAccountId)
                                  .firstOrNull
                                  ?.isCreditCard ==
                              true) ...[
                        Container(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.xs,
                            AppSpacing.lg,
                            AppSpacing.lg,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: AppBorderRadius.smallBorder,
                            border: Border.all(
                              color: isDark
                                  ? AppColors.darkBorder
                                  : AppColors.gray200,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Lock funds in bank account',
                                  style: AppTypography.bodyMedium.copyWith(
                                    color: sheetText,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                subtitle: Text(
                                  'Reserve cash to pay this credit card bill',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: sheetSecondary,
                                  ),
                                ),
                                value: lockCcFunds,
                                onChanged: (val) {
                                  setStateSheet(() => lockCcFunds = val);
                                },
                              ),
                              if (lockCcFunds) ...[
                                const SizedBox(height: AppSpacing.sm),
                                AppChoicePickerField<int>(
                                  label: 'Reserve from account',
                                  sheetTitle: 'Select account to reserve from',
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
                                          subtitle: AppFormatters.currency(
                                            acc.balance,
                                            hideDecimals: true,
                                          ),
                                          icon: Icons
                                              .account_balance_wallet_rounded,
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
                        const SizedBox(height: AppSpacing.lg),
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
                              label: 'To account',
                              sheetTitle: 'Select destination account',
                              initialValue: selectedDestinationAccountId,
                              items: eligibleDestinations
                                  .map(
                                    (acc) => AppChoiceItem<int>(
                                      value: acc.id!,
                                      label: acc.name,
                                      subtitle: AppFormatters.currency(
                                        acc.balance,
                                        hideDecimals: true,
                                      ),
                                      icon:
                                          Icons.account_balance_wallet_rounded,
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
                                        color: sheetSecondary,
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                    ],
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        style: AppTypography.bodyLarge.copyWith(
                                          color: sheetText,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (item.subtitle != null) ...[
                                      const SizedBox(width: AppSpacing.sm),
                                      Text(
                                        item.subtitle!,
                                        style: AppTypography.bodySmall.copyWith(
                                          color: sheetSecondary,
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
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      // Note Input
                      CustomInputField(
                        controller: noteController,
                        label: 'Note (optional)',
                        hint: 'e.g. Weekly grocery shopping',
                        prefixIcon: Icons.notes_rounded,
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Date Selector
                      Text(
                        'Date',
                        style: AppTypography.labelMedium.copyWith(
                          color: sheetSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                        ),
                        title: Text(
                          DateFormat('EEEE, MMM dd, yyyy')
                              .format(_selectedDate),
                          style: AppTypography.bodyLarge.copyWith(
                            color: sheetText,
                          ),
                        ),
                        trailing: Icon(
                          Icons.calendar_month_outlined,
                          size: 20,
                          color: sheetSecondary,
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
                          borderRadius: AppBorderRadius.smallBorder,
                          side: BorderSide(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.gray200,
                          ),
                        ),
                        tileColor: isDark
                            ? AppColors.darkSurfaceElevated
                            : AppColors.gray100,
                      ),
                      const SizedBox(height: AppSpacing.xxl),

                      // Submit Button
                      SizedBox(
                        width: double.infinity,
                        height: AppComponentSizes.buttonHeightMedium,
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
                            backgroundColor: isDark
                                ? AppColors.emerald400
                                : AppColors.emerald700,
                            foregroundColor: isDark
                                ? AppColors.emerald900
                                : AppColors.white,
                          ),
                          child: Text(
                            selectedType == 'income'
                                ? 'Save income'
                                : selectedType == 'transfer'
                                ? 'Save transfer'
                                : 'Save expense',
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
