import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cashflow/screens/dashboard_screen.dart';
import 'package:cashflow/screens/history_screen.dart';
import 'package:cashflow/screens/accounts_screen.dart';
import 'package:cashflow/screens/analytics_screen.dart';
import 'package:cashflow/screens/backup_restore_screen.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:cashflow/services/platform_database.dart';
import 'package:cashflow/theme/theme_constants.dart';
import 'package:cashflow/components/ledger_marks.dart';
import 'package:cashflow/components/voice_model_download_sheet.dart';
import 'package:cashflow/components/voice_recording_modal.dart';
import 'package:cashflow/services/model_management_service.dart';
import 'package:cashflow/services/voice_pipeline_coordinator.dart';
import 'package:cashflow/services/platform_security_service.dart';
import 'package:cashflow/components/walkthrough/walkthrough_controller.dart';
import 'package:cashflow/components/walkthrough/walkthrough_spotlight_overlay.dart';
import 'package:cashflow/components/walkthrough/walkthrough_keys.dart';
import 'package:cashflow/navigation/app_router.dart';
import 'package:cashflow/services/sms_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await configurePlatformDatabase();

  final dbHelper = DatabaseHelper.instance;
  await dbHelper.recoverWalkthroughDemoModeIfNeeded();
  await dbHelper.initStartupPrivacyMode();
  // Seed categories if DB is empty
  final cats = await dbHelper.readAllCategories();
  if (cats.isEmpty) {
    await dbHelper.seedDatabase();
  }

  final appLockSetting = await dbHelper.getSetting('app_lock_enabled');
  final appLockEnabled = appLockSetting == '1';

  runApp(MoneyTrackerApp(initialAppLockEnabled: appLockEnabled));
}

class MoneyTrackerApp extends StatefulWidget {
  final bool initialAppLockEnabled;
  final AppRouterDelegate? routerDelegate;
  final AppRouteInformationParser? routeInformationParser;
  final RouteInformationProvider? routeInformationProvider;

  const MoneyTrackerApp({
    super.key,
    this.initialAppLockEnabled = false,
    this.routerDelegate,
    this.routeInformationParser,
    this.routeInformationProvider,
  });

  @override
  State<MoneyTrackerApp> createState() => _MoneyTrackerAppState();
}

class _MoneyTrackerAppState extends State<MoneyTrackerApp>
    with WidgetsBindingObserver {
  ThemeMode _themeMode = ThemeMode.system;
  late bool _locked;
  late bool _appLockEnabled;
  late final AppRouterDelegate _routerDelegate;
  late final AppRouteInformationParser _routeInformationParser;

  @override
  void initState() {
    super.initState();
    _appLockEnabled = widget.initialAppLockEnabled;
    _locked = widget.initialAppLockEnabled;
    _routeInformationParser =
        widget.routeInformationParser ?? const AppRouteInformationParser();
    _routerDelegate =
        widget.routerDelegate ??
        AppRouterDelegate(
          mainScreenBuilder: (context, routePath, onNavigate, onOpenSettings) {
            return MainNavigationScreen(
              onThemeToggle: _toggleTheme,
              initialIndex: routePath.tabIndex >= 0 ? routePath.tabIndex : 0,
              initialAccountsSubTabIndex: routePath.accountsSubTabIndex,
              onTabChanged: onNavigate,
              onOpenSettings: onOpenSettings,
            );
          },
          settingsScreenBuilder: (context) => const BackupRestoreScreen(),
        );
    WidgetsBinding.instance.addObserver(this);
    SmsNotificationService.instance.initialize();
    if (_locked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryUnlock());
    } else {
      unawaited(_syncAppLock());
    }
  }

  @override
  void dispose() {
    SmsNotificationService.instance.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _syncAppLock() async {
    final enabled = await DatabaseHelper.instance.getSetting(
      'app_lock_enabled',
    );
    final isEnabled = enabled == '1';
    if (mounted && isEnabled != _appLockEnabled) {
      setState(() {
        _appLockEnabled = isEnabled;
        if (isEnabled) {
          _locked = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _tryUnlock());
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_appLockEnabled) {
        setState(() => _locked = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      unawaited(
        _syncAppLock().then((_) {
          if (_appLockEnabled && _locked) {
            unawaited(_tryUnlock());
          }
        }),
      );
    }
  }

  Future<void> _tryUnlock() async {
    final success = await PlatformSecurityService.instance.authenticate();
    if (success && mounted) {
      setState(() => _locked = false);
    }
  }

  void _toggleTheme() {
    setState(() {
      if (_themeMode == ThemeMode.light) {
        _themeMode = ThemeMode.dark;
      } else if (_themeMode == ThemeMode.dark) {
        _themeMode = ThemeMode.light;
      } else {
        // If system, switch to dark first
        _themeMode = ThemeMode.dark;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Cashflow',
        themeMode: _themeMode,
        theme: AppTheme.build(Brightness.light),
        darkTheme: AppTheme.build(Brightness.dark),
        home: Scaffold(
          body: SafeArea(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _tryUnlock,
              child: SizedBox.expand(
                child: Stack(
                  children: [
                    const Align(
                      alignment: Alignment(0, -0.6),
                      child: CashflowMark(size: 64),
                    ),
                    Center(
                      child: Builder(
                        builder: (context) {
                          final isDark =
                              Theme.of(context).brightness == Brightness.dark;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 24,
                                color: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.gray600,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'Tap to unlock',
                                style: AppTypography.bodyMedium.copyWith(
                                  color: isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.gray600,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return MaterialApp.router(
      scaffoldMessengerKey: SmsNotificationService.scaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      title: 'Cashflow',
      routeInformationParser: _routeInformationParser,
      routerDelegate: _routerDelegate,
      routeInformationProvider: widget.routeInformationProvider,
      builder: (context, child) {
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: child ?? const SizedBox.shrink(),
        );
      },
      theme: AppTheme.build(Brightness.light),
      darkTheme: AppTheme.build(Brightness.dark),
      themeMode: _themeMode,
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  final VoidCallback onThemeToggle;
  final VoicePipelineCoordinator? voiceCoordinator;
  final int initialIndex;
  final int initialAccountsSubTabIndex;
  final void Function(int index, {int? subTabIndex})? onTabChanged;
  final VoidCallback? onOpenSettings;

  const MainNavigationScreen({
    super.key,
    required this.onThemeToggle,
    this.voiceCoordinator,
    this.initialIndex = 0,
    this.initialAccountsSubTabIndex = 0,
    this.onTabChanged,
    this.onOpenSettings,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _selectedIndex;
  late int _accountsSubTabIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    _accountsSubTabIndex = widget.initialAccountsSubTabIndex;
    WalkthroughController.instance.registerNavigationCallback(_onItemTapped);
    unawaited(_checkFirstInstallWalkthrough());
  }

  @override
  void didUpdateWidget(MainNavigationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialIndex != oldWidget.initialIndex ||
        widget.initialAccountsSubTabIndex !=
            oldWidget.initialAccountsSubTabIndex) {
      setState(() {
        _selectedIndex = widget.initialIndex;
        _accountsSubTabIndex = widget.initialAccountsSubTabIndex;
      });
    }
  }

  Future<void> _checkFirstInstallWalkthrough() async {
    final completed = await DatabaseHelper.instance.getWalkthroughCompleted();
    if (!completed && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await WalkthroughController.instance.startFullWalkthrough(context);
      });
    }
  }

  void _openSettingsScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const BackupRestoreScreen()),
    );
  }

  void _onItemTapped(int index, {int? subTabIndex}) {
    setState(() {
      if (index == 3 && subTabIndex == null) {
        _accountsSubTabIndex = 0;
      } else if (subTabIndex != null) {
        _accountsSubTabIndex = subTabIndex;
      }
      _selectedIndex = index;
    });
    widget.onTabChanged?.call(index, subTabIndex: subTabIndex);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = AppBreakpoints.isWide(context);

    final List<Widget> screens = [
      DashboardScreen(onNavigateTab: _onItemTapped),
      const HistoryScreen(),
      const AnalyticsScreen(),
      AccountsScreen(
        initialTabIndex: _accountsSubTabIndex,
        onTabChanged: (subTab) {
          setState(() {
            _accountsSubTabIndex = subTab;
          });
        },
      ),
    ];

    final titles = [
      'Cashflow',
      'Activity ledger',
      'Spending analytics',
      _accountsSubTabIndex == 1
          ? 'Monthly budgets'
          : _accountsSubTabIndex == 2
          ? 'Sinking funds'
          : 'Accounts',
    ];
    final iconColor = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    final titleStyle = AppTypography.titleLarge.copyWith(
      color: isDark ? AppColors.darkText : AppColors.gray900,
    );
    final appBarActions = <Widget>[
      IconButton(
        tooltip: 'Settings',
        icon: Icon(Icons.settings_outlined, color: iconColor, size: 20),
        onPressed: _openSettingsScreen,
      ),
      IconButton(
        tooltip: 'Toggle theme',
        onPressed: widget.onThemeToggle,
        icon: Icon(
          isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          color: iconColor,
          size: 20,
        ),
      ),
      const SizedBox(width: AppSpacing.sm),
    ];
    final hairline = isDark ? AppColors.darkBorder : AppColors.gray200;

    final contentScaffold = Scaffold(
      appBar: AppBar(
        title: Text(titles[_selectedIndex], style: titleStyle),
        actions: appBarActions,
      ),
      body: AnimatedBuilder(
        animation: ModelManagementService.instance,
        builder: (context, child) {
          final modelService = ModelManagementService.instance;
          final isDownloading =
              modelService.isDownloading ||
              modelService.status == ModelPackStatus.verifying;

          return Column(
            children: [
              if (isDownloading)
                _buildGlobalDownloadBanner(context, modelService, isDark),
              Expanded(child: child!),
            ],
          );
        },
        child: IndexedStack(index: _selectedIndex, children: screens),
      ),
    );

    final scaffold = isWide
        ? Scaffold(
            body: Row(
              children: [
                _buildNavigationRail(isDark),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: isDark ? AppColors.darkBorder : AppColors.gray200,
                ),
                Expanded(child: contentScaffold),
              ],
            ),
          )
        : Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  if (_selectedIndex == 0) ...[
                    const CashflowMark(size: 24),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Text(titles[_selectedIndex], style: titleStyle),
                ],
              ),
              actions: appBarActions,
            ),
            body: AnimatedBuilder(
              animation: ModelManagementService.instance,
              builder: (context, child) {
                final modelService = ModelManagementService.instance;
                final isDownloading =
                    modelService.isDownloading ||
                    modelService.status == ModelPackStatus.verifying;

                return Column(
                  children: [
                    if (isDownloading)
                      _buildGlobalDownloadBanner(context, modelService, isDark),
                    Expanded(child: child!),
                  ],
                );
              },
              child: IndexedStack(index: _selectedIndex, children: screens),
            ),
            bottomNavigationBar: DecoratedBox(
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.white,
                border: Border(top: BorderSide(color: hairline)),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 64,
                  child: Row(
                    children: [
                      _buildNavItem(
                        index: 0,
                        icon: Icons.dashboard_outlined,
                        selectedIcon: Icons.dashboard_rounded,
                        label: 'Home',
                        isDark: isDark,
                      ),
                      _buildNavItem(
                        index: 1,
                        icon: Icons.receipt_long_outlined,
                        selectedIcon: Icons.receipt_long_rounded,
                        label: 'Activity',
                        isDark: isDark,
                      ),
                      _buildVoiceCenterButton(isDark),
                      _buildNavItem(
                        index: 2,
                        icon: Icons.pie_chart_outline_rounded,
                        selectedIcon: Icons.pie_chart_rounded,
                        label: 'Analytics',
                        isDark: isDark,
                      ),
                      _buildNavItem(
                        index: 3,
                        icon: Icons.account_balance_outlined,
                        selectedIcon: Icons.account_balance_rounded,
                        label: 'Accounts',
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

    final mainContent = ListenableBuilder(
      listenable: WalkthroughController.instance,
      builder: (context, _) {
        final isTourActive = WalkthroughController.instance.isTourActive;
        final currentStep = WalkthroughController.instance.currentStepIndex;

        return Stack(
          children: [
            scaffold,
            if (isTourActive)
              Positioned.fill(
                child: WalkthroughSpotlightOverlay(
                  currentStepIndex: currentStep,
                  onNext: WalkthroughController.instance.nextStep,
                  onPrevious: WalkthroughController.instance.previousStep,
                  onExit: () =>
                      WalkthroughController.instance.exitTour(context),
                  onFinish: () =>
                      WalkthroughController.instance.finishTour(context),
                ),
              ),
          ],
        );
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true):
            _handleVoiceFabTap,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _handleVoiceFabTap,
        const SingleActivator(LogicalKeyboardKey.comma, meta: true):
            _openSettingsScreen,
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            _openSettingsScreen,
        const SingleActivator(LogicalKeyboardKey.digit1, meta: true): () =>
            _onItemTapped(0),
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _onItemTapped(0),
        const SingleActivator(LogicalKeyboardKey.digit2, meta: true): () =>
            _onItemTapped(1),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _onItemTapped(1),
        const SingleActivator(LogicalKeyboardKey.digit3, meta: true): () =>
            _onItemTapped(2),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _onItemTapped(2),
        const SingleActivator(LogicalKeyboardKey.digit4, meta: true): () =>
            _onItemTapped(3),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _onItemTapped(3),
        const SingleActivator(LogicalKeyboardKey.keyT, meta: true):
            widget.onThemeToggle,
        const SingleActivator(LogicalKeyboardKey.keyT, control: true):
            widget.onThemeToggle,
      },
      child: Focus(autofocus: true, child: mainContent),
    );
  }

  Widget _buildGlobalDownloadBanner(
    BuildContext context,
    ModelManagementService modelService,
    bool isDark,
  ) {
    final pct = (modelService.progress * 100).toStringAsFixed(0);
    final isVerifying = modelService.status == ModelPackStatus.verifying;

    return Material(
      color: isDark ? AppColors.darkSurfaceElevated : AppColors.emerald50,
      elevation: 2,
      child: InkWell(
        key: const Key('global_model_download_banner'),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  const BackupRestoreScreen(scrollToVoiceModels: true),
            ),
          );
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs + 2,
              ),
              child: Row(
                children: [
                  Icon(
                    isVerifying
                        ? Icons.security_rounded
                        : Icons.downloading_rounded,
                    color: AppColors.emerald600,
                    size: 18,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      isVerifying
                          ? 'Verifying AI model pack…'
                          : 'Downloading AI model pack · $pct%',
                      style: AppTypography.labelSmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.darkText : AppColors.gray900,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Details',
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.emerald600,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: AppColors.emerald600,
                  ),
                ],
              ),
            ),
            LinearProgressIndicator(
              value: isVerifying ? null : modelService.progress,
              backgroundColor: isDark
                  ? AppColors.darkBorder
                  : AppColors.emerald100,
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.emerald600,
              ),
              minHeight: 2.5,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleVoiceFabTap() async {
    final isInstalled =
        kIsWeb || await ModelManagementService.instance.isModelPackInstalled();
    if (!mounted) return;
    if (!isInstalled) {
      unawaited(VoiceModelDownloadSheet.show(context));
    } else {
      unawaited(
        VoiceRecordingModal.show(context, coordinator: widget.voiceCoordinator),
      );
    }
  }

  Widget _buildVoiceRailButton(bool isDark) {
    final color = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    return Tooltip(
      message: 'Log by voice',
      child: Container(
        key: WalkthroughKeys.voiceFabKey,
        child: InkWell(
          key: const Key('dashboard_voice_entry_fab'),
          mouseCursor: SystemMouseCursors.click,
          onTap: _handleVoiceFabTap,
          borderRadius: AppBorderRadius.smallBorder,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 32,
                  width: 56,
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.gray100,
                    borderRadius: AppBorderRadius.pillBorder,
                  ),
                  child: Icon(Icons.mic_none_rounded, color: color, size: 20),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Voice',
                  style: AppTypography.labelSmall.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavigationRail(bool isDark) {
    final selected = isDark ? AppColors.darkText : AppColors.gray900;
    final unselected = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    return NavigationRail(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
      selectedIndex: _selectedIndex,
      onDestinationSelected: _onItemTapped,
      labelType: NavigationRailLabelType.all,
      minWidth: 72,
      groupAlignment: -0.85,
      leading: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.md,
          bottom: AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CashflowMark(size: 32),
            const SizedBox(height: AppSpacing.lg),
            _buildVoiceRailButton(isDark),
          ],
        ),
      ),
      selectedIconTheme: IconThemeData(color: selected, size: 20),
      unselectedIconTheme: IconThemeData(color: unselected, size: 20),
      selectedLabelTextStyle: AppTypography.labelSmall.copyWith(
        color: selected,
      ),
      unselectedLabelTextStyle: AppTypography.labelSmall.copyWith(
        color: unselected,
      ),
      indicatorColor: isDark
          ? AppColors.darkSurfaceElevated
          : AppColors.emerald50,
      destinations: const [
        NavigationRailDestination(
          icon: KeyedSubtree(
            key: Key('nav_item_0'),
            child: Icon(Icons.dashboard_outlined),
          ),
          selectedIcon: KeyedSubtree(
            key: Key('nav_item_0'),
            child: Icon(Icons.dashboard_rounded),
          ),
          label: Text('Home'),
        ),
        NavigationRailDestination(
          icon: KeyedSubtree(
            key: Key('nav_item_1'),
            child: Icon(Icons.receipt_long_outlined),
          ),
          selectedIcon: KeyedSubtree(
            key: Key('nav_item_1'),
            child: Icon(Icons.receipt_long_rounded),
          ),
          label: Text('Activity'),
        ),
        NavigationRailDestination(
          icon: KeyedSubtree(
            key: Key('nav_item_2'),
            child: Icon(Icons.pie_chart_outline_rounded),
          ),
          selectedIcon: KeyedSubtree(
            key: Key('nav_item_2'),
            child: Icon(Icons.pie_chart_rounded),
          ),
          label: Text('Analytics'),
        ),
        NavigationRailDestination(
          icon: KeyedSubtree(
            key: Key('nav_item_3'),
            child: Icon(Icons.account_balance_outlined),
          ),
          selectedIcon: KeyedSubtree(
            key: Key('nav_item_3'),
            child: Icon(Icons.account_balance_rounded),
          ),
          label: Text('Accounts'),
        ),
      ],
    );
  }

  /// Voice sits in the middle of the bar as an action, drawn like the tabs
  /// around it on a raised neutral pill so it reads as "do", not "go to".
  Widget _buildVoiceCenterButton(bool isDark) {
    final color = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    return Expanded(
      child: Tooltip(
        message: 'Log by voice',
        child: Container(
          key: WalkthroughKeys.voiceFabKey,
          child: InkWell(
            key: const Key('dashboard_voice_entry_fab'),
            mouseCursor: SystemMouseCursors.click,
            onTap: _handleVoiceFabTap,
            borderRadius: AppBorderRadius.smallBorder,
            child: _navItemBody(
              icon: Icons.mic_none_rounded,
              label: 'Voice',
              color: color,
              pillColor: isDark
                  ? AppColors.darkSurfaceElevated
                  : AppColors.gray100,
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItemBody({
    required IconData icon,
    required String label,
    required Color color,
    required Color pillColor,
    FontWeight weight = FontWeight.w400,
  }) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          height: 28,
          width: 52,
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: AppBorderRadius.pillBorder,
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(
            color: color,
            fontWeight: weight,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required bool isDark,
  }) {
    final isSelected = _selectedIndex == index;
    final color = isSelected
        ? (isDark ? AppColors.emerald400 : AppColors.emerald700)
        : (isDark ? AppColors.darkTextSecondary : AppColors.gray600);

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('nav_item_$index'),
          mouseCursor: SystemMouseCursors.click,
          onTap: () => _onItemTapped(index),
          borderRadius: AppBorderRadius.smallBorder,
          child: _navItemBody(
            icon: isSelected ? selectedIcon : icon,
            label: label,
            color: color,
            pillColor: isSelected
                ? (isDark ? AppColors.darkSurfaceElevated : AppColors.emerald50)
                : Colors.transparent,
            weight: isSelected ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
