import 'package:flutter/material.dart';

/// Represents a single educational slide in the concept deck.
class WalkthroughConcept {
  final String title;
  final String tag;
  final String description;
  final String? formula;
  final IconData icon;
  final List<String> bulletPoints;

  const WalkthroughConcept({
    required this.title,
    required this.tag,
    required this.description,
    this.formula,
    required this.icon,
    required this.bulletPoints,
  });
}

/// The 5 core architectural and financial concepts of Cashflow.
const List<WalkthroughConcept> kWalkthroughConcepts = [
  WalkthroughConcept(
    title: '100% offline & private',
    tag: 'Offline-first privacy',
    description: 'Your financial data never leaves your device. Cashflow has zero cloud servers, zero trackers, and zero network dependencies.',
    formula: 'Zero cloud sync · local SQLite storage',
    icon: Icons.shield_outlined,
    bulletPoints: [
      'Complete local ownership of your records',
      'Encrypted on-device SQLite database',
      'Instant privacy masking for public spaces',
    ],
  ),
  WalkthroughConcept(
    title: 'Safe-to-spend usable balance',
    tag: 'Truly disposable cash',
    description: 'Never accidentally spend money earmarked for savings. Cashflow isolates your actual disposable cash from locked goal funds.',
    formula: 'Safe-to-spend = physical balance − goal locks',
    icon: Icons.account_balance_wallet_outlined,
    bulletPoints: [
      'Separates true spending cash from bank totals',
      'Guarantees your savings remain untouched',
      'Clamped at ₹0 if commitments exceed funds',
    ],
  ),
  WalkthroughConcept(
    title: 'Virtual goal locks',
    tag: 'Virtual sinking funds',
    description: 'Reserve funds inside your existing bank accounts for specific goals without opening new accounts or transferring between banks.',
    formula: 'Earmark funds within any account',
    icon: Icons.lock_outline_rounded,
    bulletPoints: [
      'Virtual envelope reservations within accounts',
      'Lock funds with one tap to protect goals',
      'Release funds or execute goal purchases',
    ],
  ),
  WalkthroughConcept(
    title: 'Payday cycle & daily burn',
    tag: 'Salary-anchored pacing',
    description: 'Budget along your real income rhythm. Anchor your monthly spending period to your actual payday rather than calendar month boundaries.',
    formula: 'Daily burn pace = allowable / actual spend rate',
    icon: Icons.calendar_month_outlined,
    bulletPoints: [
      'Configure your monthly salary day in Settings',
      'Real-time daily burn pace alerts you when rushing',
      'Budgets pace smoothly until your next paycheck',
    ],
  ),
  WalkthroughConcept(
    title: 'Private voice journaling',
    tag: 'On-device AI logging',
    description: 'Speak naturally to log expenses in seconds. On-device Whisper and local SLM models parse spoken sentences into draft transactions with zero server calls.',
    formula: 'Spoken voice → local SLM → draft transaction',
    icon: Icons.mic_none_rounded,
    bulletPoints: [
      '100% on-device speech-to-text & parsing',
      'Account, category & amount recognition',
      'Review and edit drafts before anything is saved',
    ],
  ),
];

/// Step target identifiers for the live UI spotlight walkthrough.
enum SpotlightTargetId {
  balanceCard,
  privacyToggle,
  voiceFab,
  goalsTab,
  accountsTab,
}

/// Represents a single spotlight step in the guided screen tour.
class SpotlightStep {
  final SpotlightTargetId targetId;
  final String title;
  final String description;
  final int tabIndex;
  final int? subTabIndex;
  final String badgeText;

  const SpotlightStep({
    required this.targetId,
    required this.title,
    required this.description,
    required this.tabIndex,
    this.subTabIndex,
    required this.badgeText,
  });
}

/// Ordered sequence of spotlight steps covering Dashboard, Goals, and Accounts.
const List<SpotlightStep> kSpotlightSteps = [
  SpotlightStep(
    targetId: SpotlightTargetId.balanceCard,
    title: 'Safe-to-spend balance card',
    description: 'This is your real disposable cash after deducting all active goal locks. It shows your physical cash minus locked allocations.',
    tabIndex: 0,
    badgeText: 'Dashboard',
  ),
  SpotlightStep(
    targetId: SpotlightTargetId.privacyToggle,
    title: 'Privacy mode toggle',
    description: 'Tap this eye icon anytime to mask your balances and transaction amounts with bullet points when you are in public.',
    tabIndex: 0,
    badgeText: 'Privacy',
  ),
  SpotlightStep(
    targetId: SpotlightTargetId.voiceFab,
    title: 'AI voice journaling & quick add',
    description: 'Tap the center microphone button to speak your expenses naturally. Cashflow transcribes and drafts transactions 100% offline.',
    tabIndex: 0,
    badgeText: 'Quick entry',
  ),
  SpotlightStep(
    targetId: SpotlightTargetId.goalsTab,
    title: 'Sinking funds & goal locks',
    description: 'Goals let you earmark savings for emergency funds, vacations, or gadgets directly inside your existing bank accounts.',
    tabIndex: 3,
    subTabIndex: 2,
    badgeText: 'Sinking funds',
  ),
  SpotlightStep(
    targetId: SpotlightTargetId.accountsTab,
    title: 'Accounts & physical cash',
    description: 'Track balances across your bank accounts, cash wallets, and credit cards. Your total physical cash aggregates right here.',
    tabIndex: 3,
    subTabIndex: 0,
    badgeText: 'Accounts',
  ),
];
