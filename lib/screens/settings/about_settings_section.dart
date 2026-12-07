part of '../backup_restore_screen.dart';

class AboutSettingsSection extends StatefulWidget {
  const AboutSettingsSection({super.key});

  @override
  State<AboutSettingsSection> createState() => _AboutSettingsSectionState();
}

class _AboutSettingsSectionState extends State<AboutSettingsSection> {
  static const Color bmcYellow = Color(0xFFFFDD00);

  @override
  void initState() {
    super.initState();
    if (AppConfig.enablePlayStoreTips) {
      BillingService.instance.onPurchaseCompleted = _onTipCompleted;
      unawaited(BillingService.instance.initialize());
    }
  }

  @override
  void dispose() {
    BillingService.instance.onPurchaseCompleted = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionHeader('App Walkthrough & Concepts', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildWalkthroughCard(isDark),
        const SizedBox(height: AppSpacing.xl),
        if (AppConfig.enableExternalDonations ||
            AppConfig.enablePlayStoreTips) ...[
          _buildSectionHeader('Support & Open Source', isDark),
          const SizedBox(height: AppSpacing.xs),
          _buildSupportDevelopmentCard(isDark),
          const SizedBox(height: AppSpacing.xl),
        ],
        _buildSectionHeader('System & About', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildAboutSystemCard(isDark),
        const SizedBox(height: AppSpacing.md),
        _buildDeveloperFooter(isDark),
        const SizedBox(height: AppSpacing.huge),
      ],
    );
  }

  // --- APP WALKTHROUGH & CONCEPTS CARD ---
  Widget _buildWalkthroughCard(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.white,
        borderRadius: AppBorderRadius.xlargeBorder,
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.gray200,
          width: 1,
        ),
        boxShadow: isDark ? [] : [AppShadows.level1],
      ),
      child: Column(
        children: [
          _buildSettingsTile(
            key: const Key('settings_full_walkthrough_tile'),
            icon: Icons.auto_stories_outlined,
            iconColor: AppColors.emerald700,
            title: 'Start Full Walkthrough',
            subtitle:
                'Concepts overview followed by live interactive screen tour',
            onTap: () {
              Navigator.pop(context);
              unawaited(
                WalkthroughController.instance.startFullWalkthrough(context),
              );
            },
            isDark: isDark,
          ),
          const Divider(height: 1),
          _buildSettingsTile(
            key: const Key('settings_review_concepts_tile'),
            icon: Icons.lightbulb_outline_rounded,
            iconColor: AppColors.warning,
            title: 'Review Core Concepts',
            subtitle: 'Safe-to-Spend, Virtual Goal Locks & Payday Cycle Pacing',
            onTap: () {
              unawaited(
                WalkthroughController.instance.startConceptReview(context),
              );
            },
            isDark: isDark,
          ),
          const Divider(height: 1),
          _buildSettingsTile(
            key: const Key('settings_screen_tour_tile'),
            icon: Icons.explore_outlined,
            iconColor: AppColors.info,
            title: 'Interactive Screen Tour',
            subtitle: 'Spotlight tour across screens with temporary demo data',
            onTap: () {
              Navigator.pop(context);
              unawaited(
                WalkthroughController.instance.startScreenTour(context),
              );
            },
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  // --- SUPPORT DEVELOPMENT & TIPS ---
  Future<void> _openExternalUrl(String urlString, String errorMessage) async {
    final uri = Uri.parse(urlString);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage)));
      }
    }
  }

  Future<void> _openBuyMeACoffee() => _openExternalUrl(
    AppConfig.buyMeACoffeeUrl,
    'Could not open browser to visit support page.',
  );

  void _onTipCompleted() {
    if (!mounted) return;
    unawaited(
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: const RoundedRectangleBorder(
            borderRadius: AppBorderRadius.largeBorder,
          ),
          title: const Row(
            children: [Text('☕'), SizedBox(width: 8), Text('Thank You!')],
          ),
          content: const Text(
            'Thank you so much for supporting Cashflow! Your contribution directly fuels open-source, private, and offline development.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSupportDevelopmentCard(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: AppBorderRadius.largeBorder,
        border: Border.all(
          color: isDark
              ? bmcYellow.withValues(alpha: 0.25)
              : bmcYellow.withValues(alpha: 0.6),
          width: 1.5,
        ),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                  color: bmcYellow.withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: bmcYellow.withValues(alpha: 0.4),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/icon/bmc_cup_icon.png',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Support Development',
                      style: AppTypography.titleMedium.copyWith(
                        color: isDark ? AppColors.darkText : AppColors.gray900,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '100% Free, Private & Offline',
                      style: AppTypography.bodySmall.copyWith(
                        color: isDark ? AppColors.gray400 : AppColors.gray600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Cashflow has zero ads, zero trackers, and zero subscriptions. If this app helps manage your budget, buying a coffee directly fuels continuous maintenance and new features!',
            style: AppTypography.bodyMedium.copyWith(
              color: isDark ? AppColors.gray300 : AppColors.gray700,
              height: 1.45,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (AppConfig.enableExternalDonations) ...[
            Material(
              key: const Key('buy_me_a_coffee_button'),
              color: bmcYellow,
              borderRadius: BorderRadius.circular(14),
              elevation: 2,
              shadowColor: bmcYellow.withValues(alpha: 0.4),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _openBuyMeACoffee,
                child: Container(
                  width: double.infinity,
                  height: 52,
                  alignment: Alignment.center,
                  child: Image.asset(
                    'assets/icon/bmc_official_button.png',
                    height: 48,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ] else if (AppConfig.enablePlayStoreTips) ...[
            _buildPlayStoreTipJar(isDark),
          ],
        ],
      ),
    );
  }

  Widget _buildPlayStoreTipJar(bool isDark) {
    return ListenableBuilder(
      listenable: BillingService.instance,
      builder: (context, _) {
        final billing = BillingService.instance;
        if (billing.isLoading) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }

        if (!billing.isAvailable || billing.products.isEmpty) {
          final message = !billing.isAvailable
              ? 'Unable to connect to Google Play Store. Please ensure Play Store is available and connected.'
              : (billing.errorMessage ??
                    'Google Play products pending setup in Play Console or testing track.');

          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.gray50,
              borderRadius: AppBorderRadius.mediumBorder,
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.gray200,
              ),
            ),
            child: Column(
              children: [
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: isDark ? AppColors.gray400 : AppColors.gray600,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  key: const Key('retry_billing_button'),
                  onPressed: () => BillingService.instance.initialize(),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Check Connection'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: isDark
                        ? AppColors.primaryLight
                        : AppColors.primary,
                  ),
                ),
              ],
            ),
          );
        }

        return Material(
          key: const Key('play_store_buy_coffee_button'),
          color: bmcYellow,
          borderRadius: BorderRadius.circular(14),
          elevation: 2,
          shadowColor: bmcYellow.withValues(alpha: 0.4),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _showPlayStoreCoffeeBottomSheet(context, isDark),
            child: Container(
              width: double.infinity,
              height: 52,
              alignment: Alignment.center,
              child: Image.asset(
                'assets/icon/bmc_official_button.png',
                height: 48,
                fit: BoxFit.contain,
              ),
            ),
          ),
        );
      },
    );
  }

  void _showPlayStoreCoffeeBottomSheet(BuildContext context, bool isDark) {
    unawaited(
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) {
          return ListenableBuilder(
            listenable: BillingService.instance,
            builder: (context, _) {
              final billing = BillingService.instance;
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
                    crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: bmcYellow,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: bmcYellow.withValues(alpha: 0.4),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Image.asset(
                              'assets/icon/bmc_cup_icon.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Buy Me a Coffee',
                                  style: AppTypography.titleMedium.copyWith(
                                    color: isDark
                                        ? AppColors.darkText
                                        : AppColors.gray900,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Support ongoing development via Google Play',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: isDark
                                        ? AppColors.gray400
                                        : AppColors.gray600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            tooltip: 'Close',
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      ...billing.products.map((product) {
                        final isDouble = product.id.contains('double');
                        final isPot = product.id.contains('pot');
                        final assetImage = BillingService.productIconAsset(
                          product.id,
                        );
                        final title = isPot
                            ? 'Coffee Pot'
                            : (isDouble ? '2 Coffees' : '1 Coffee');
                        final tagline = BillingService.productTagline(
                          product.id,
                        );

                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Material(
                            key: Key('tip_button_${product.id}'),
                            color: isDark
                                ? AppColors.darkSurfaceElevated
                                : AppColors.gray50,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: billing.purchasePending
                                  ? null
                                  : () => billing.buyProduct(product),
                              child: Container(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isDark
                                        ? AppColors.darkBorder
                                        : AppColors.gray200,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.white,
                                        border: Border.all(
                                          color: isDark
                                              ? AppColors.darkBorder
                                              : AppColors.gray200,
                                          width: 1.5,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: isDark ? 0.3 : 0.08,
                                            ),
                                            blurRadius: 4,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: ClipOval(
                                        child: Image.asset(
                                          assetImage,
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                          excludeFromSemantics: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title,
                                            style: AppTypography.titleMedium
                                                .copyWith(
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark
                                                      ? AppColors.darkText
                                                      : AppColors.gray900,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            tagline,
                                            style: AppTypography.bodySmall
                                                .copyWith(
                                                  color: isDark
                                                      ? AppColors.gray400
                                                      : AppColors.gray600,
                                                  height: 1.25,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppColors.emerald900.withValues(
                                                alpha: 0.4,
                                              )
                                            : AppColors.emerald50,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: isDark
                                              ? AppColors.emerald700
                                              : AppColors.emerald600,
                                        ),
                                      ),
                                      child: Text(
                                        product.price,
                                        style: AppTypography.labelMedium
                                            .copyWith(
                                              color: isDark
                                                  ? AppColors.emerald400
                                                  : AppColors.emerald700,
                                              fontWeight: FontWeight.bold,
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
                      if (billing.purchasePending) ...[
                        const SizedBox(height: AppSpacing.sm),
                        const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ],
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

  // --- 6. ABOUT & SYSTEM INFO CARD ---
  Widget _buildAboutSystemCard(bool isDark) {
    return CustomCard(
      child: Column(
        children: [
          _buildInfoRow('Application', 'Cashflow', isDark),
          const Divider(height: 16),
          _buildInfoRow('Version', '4.17.1 (Build 34)', isDark),
          const Divider(height: 16),
          _buildInfoRow('Storage Engine', 'SQLite (Local-First)', isDark),
          const Divider(height: 16),
          _buildInfoRow('License', 'GNU GPLv3', isDark),
          const Divider(height: 16),
          _buildInfoRow('Default Currency', '₹ INR (Indian Rupee)', isDark),
          const Divider(height: 16),
          _buildInfoRow(
            'Balance Logic',
            'Usable = Total - Locked goals',
            isDark,
            isAccent: true,
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(
    String label,
    String value,
    bool isDark, {
    bool isAccent = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(
            color: isDark ? AppColors.gray400 : AppColors.gray600,
          ),
        ),
        Text(
          value,
          style: AppTypography.labelSmall.copyWith(
            fontWeight: FontWeight.bold,
            color: isAccent
                ? AppColors.emerald700
                : (isDark ? AppColors.darkText : AppColors.gray900),
          ),
        ),
      ],
    );
  }

  Widget _buildDeveloperFooter(bool isDark) {
    final textColor = isDark ? AppColors.gray400 : AppColors.gray600;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.gray200;
    final footerBg = isDark ? AppColors.darkSurface : Colors.white;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: footerBg,
        borderRadius: AppBorderRadius.mediumBorder,
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: isDark
                        ? const [AppColors.emerald700, AppColors.emerald500]
                        : const [AppColors.emerald600, AppColors.emerald400],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color:
                          (isDark ? AppColors.emerald500 : AppColors.emerald600)
                              .withValues(alpha: 0.3),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  'YV',
                  style: AppTypography.labelSmall.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Created by ${AppConfig.developerName}',
                      style: AppTypography.bodySmall.copyWith(
                        color: isDark ? AppColors.darkText : AppColors.gray900,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 12,
                          color: isDark
                              ? AppColors.emerald400
                              : AppColors.emerald700,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Open Source & Offline-First',
                          style: AppTypography.labelSmall.copyWith(
                            color: textColor,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _buildSocialChip(
                  key: const Key('developer_github_button'),
                  label: 'GitHub',
                  icon: Icons.code_rounded,
                  isDark: isDark,
                  onTap: () => _openExternalUrl(
                    AppConfig.gitHubUrl,
                    'Could not open GitHub repository.',
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _buildSocialChip(
                  key: const Key('developer_linkedin_button'),
                  label: 'LinkedIn',
                  icon: Icons.person_outline_rounded,
                  isDark: isDark,
                  onTap: () => _openExternalUrl(
                    AppConfig.linkedInUrl,
                    'Could not open LinkedIn profile.',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSocialChip({
    required Key key,
    required String label,
    required IconData icon,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray50,
      borderRadius: AppBorderRadius.smallBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppBorderRadius.smallBorder,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: AppBorderRadius.smallBorder,
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.gray200,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: isDark ? AppColors.primaryLight : AppColors.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelSmall.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: isDark ? AppColors.darkText : AppColors.gray900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
