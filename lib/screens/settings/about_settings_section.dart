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
        _buildSectionHeader('App walkthrough & concepts', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildWalkthroughCard(isDark),
        const SizedBox(height: AppSpacing.xxxl),
        if (AppConfig.enableExternalDonations ||
            AppConfig.enablePlayStoreTips) ...[
          _buildSectionHeader('Support & open source', isDark),
          const SizedBox(height: AppSpacing.xs),
          _buildSupportDevelopmentCard(isDark),
          const SizedBox(height: AppSpacing.xxxl),
        ],
        _buildSectionHeader('System & about', isDark),
        const SizedBox(height: AppSpacing.xs),
        _buildAboutSystemCard(isDark),
        const SizedBox(height: AppSpacing.md),
        _buildDeveloperFooter(isDark),
      ],
    );
  }

  // --- APP WALKTHROUGH & CONCEPTS ---
  Widget _buildWalkthroughCard(bool isDark) {
    return _settingsGroup(isDark, [
      _settingsRow(
        key: const Key('settings_full_walkthrough_tile'),
        icon: Icons.auto_stories_outlined,
        title: 'Start full walkthrough',
        subtitle: 'Concepts overview followed by live interactive screen tour',
        onTap: () {
          Navigator.pop(context);
          unawaited(
            WalkthroughController.instance.startFullWalkthrough(context),
          );
        },
        isDark: isDark,
      ),
      _settingsRow(
        key: const Key('settings_review_concepts_tile'),
        icon: Icons.lightbulb_outline_rounded,
        title: 'Review core concepts',
        subtitle: 'Safe-to-Spend, virtual goal locks & payday cycle pacing',
        onTap: () {
          unawaited(WalkthroughController.instance.startConceptReview(context));
        },
        isDark: isDark,
      ),
      _settingsRow(
        key: const Key('settings_screen_tour_tile'),
        icon: Icons.explore_outlined,
        title: 'Interactive screen tour',
        subtitle: 'Spotlight tour across screens with temporary demo data',
        onTap: () {
          Navigator.pop(context);
          unawaited(WalkthroughController.instance.startScreenTour(context));
        },
        isDark: isDark,
      ),
    ]);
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
          title: const Text('Thank you'),
          content: const Text(
            'Thank you so much for supporting Cashflow. Your contribution directly fuels open-source, private, and offline development.',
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

  /// The official Buy Me a Coffee button artwork; its yellow is the brand's.
  Widget _buildBmcButton({required Key key, required VoidCallback onTap}) {
    return Material(
      key: key,
      color: bmcYellow,
      borderRadius: AppBorderRadius.smallBorder,
      child: InkWell(
        borderRadius: AppBorderRadius.smallBorder,
        onTap: onTap,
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
  }

  Widget _buildBmcCup() {
    return ClipRRect(
      borderRadius: AppBorderRadius.smallBorder,
      child: Image.asset(
        'assets/icon/bmc_cup_icon.png',
        width: 36,
        height: 36,
        fit: BoxFit.cover,
      ),
    );
  }

  Widget _buildSupportDevelopmentCard(bool isDark) {
    return _settingsGroup(isDark, [
      _groupBlock(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _buildBmcCup(),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Support development',
                        style: AppTypography.bodyLarge.copyWith(
                          fontWeight: FontWeight.w500,
                          color: _textPrimary(isDark),
                        ),
                      ),
                      Text(
                        'Free, private & offline',
                        style: AppTypography.bodySmall.copyWith(
                          color: _textMuted(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Cashflow has zero ads, zero trackers, and zero subscriptions. If this app helps manage your budget, buying a coffee directly fuels continuous maintenance and new features.',
              style: AppTypography.bodyMedium.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (AppConfig.enableExternalDonations)
              _buildBmcButton(
                key: const Key('buy_me_a_coffee_button'),
                onTap: _openBuyMeACoffee,
              )
            else if (AppConfig.enablePlayStoreTips)
              _buildPlayStoreTipJar(isDark),
          ],
        ),
      ),
    ]);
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
              color: _raised(isDark),
              borderRadius: AppBorderRadius.smallBorder,
            ),
            child: Column(
              children: [
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: _textSecondary(isDark),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  key: const Key('retry_billing_button'),
                  onPressed: () => BillingService.instance.initialize(),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Check connection'),
                ),
              ],
            ),
          );
        }

        return _buildBmcButton(
          key: const Key('play_store_buy_coffee_button'),
          onTap: () => _showPlayStoreCoffeeBottomSheet(context, isDark),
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
          borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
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
                      _sheetHandle(isDark),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          _buildBmcCup(),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Buy Me a Coffee',
                                  style: AppTypography.titleMedium.copyWith(
                                    color: _textPrimary(isDark),
                                  ),
                                ),
                                Text(
                                  'Support ongoing development via Google Play',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: _textSecondary(isDark),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: _textSecondary(isDark),
                            ),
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
                            ? 'Coffee pot'
                            : (isDouble ? '2 coffees' : '1 coffee');
                        final tagline = BillingService.productTagline(
                          product.id,
                        );

                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Material(
                            key: Key('tip_button_${product.id}'),
                            color: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: AppBorderRadius.smallBorder,
                              side: BorderSide(color: _hairline(isDark)),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: billing.purchasePending
                                  ? null
                                  : () => billing.buyProduct(product),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Row(
                                  children: [
                                    ClipOval(
                                      child: Image.asset(
                                        assetImage,
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.cover,
                                        excludeFromSemantics: true,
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
                                            style: AppTypography.bodyLarge
                                                .copyWith(
                                                  fontWeight: FontWeight.w500,
                                                  color: _textPrimary(isDark),
                                                ),
                                          ),
                                          Text(
                                            tagline,
                                            style: AppTypography.bodySmall
                                                .copyWith(
                                                  color: _textSecondary(isDark),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Text(
                                      product.price,
                                      style: AppTypography.bodyLarge.copyWith(
                                        fontWeight: FontWeight.w500,
                                        color: _accent(isDark),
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

  // --- 6. ABOUT & SYSTEM INFO ---
  Widget _buildAboutSystemCard(bool isDark) {
    return _settingsGroup(isDark, [
      _buildInfoRow('Application', 'Cashflow', isDark),
      _buildInfoRow('Version', '4.17.1 (Build 34)', isDark),
      _buildInfoRow('Storage engine', 'SQLite (local-first)', isDark),
      _buildInfoRow('License', 'GNU GPLv3', isDark),
      _buildInfoRow('Default currency', '₹ INR (Indian Rupee)', isDark),
      _buildInfoRow('Balance logic', 'Usable = Total − Locked goals', isDark),
    ]);
  }

  Widget _buildInfoRow(String label, String value, bool isDark) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Text(
              label,
              style: AppTypography.bodyMedium.copyWith(
                color: _textSecondary(isDark),
              ),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: AppTypography.bodyMedium.copyWith(
                  color: _textPrimary(isDark),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeveloperFooter(bool isDark) {
    return _settingsGroup(isDark, [
      _groupBlock(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _raised(isDark),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'YV',
                    style: AppTypography.labelMedium.copyWith(
                      color: _textSecondary(isDark),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Created by ${AppConfig.developerName}',
                        style: AppTypography.bodyMedium.copyWith(
                          color: _textPrimary(isDark),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        'Open source & offline-first',
                        style: AppTypography.bodySmall.copyWith(
                          color: _textMuted(isDark),
                        ),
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
      ),
    ]);
  }

  Widget _buildSocialChip({
    required Key key,
    required String label,
    required IconData icon,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return OutlinedButton.icon(
      key: key,
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: _textSecondary(isDark)),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
