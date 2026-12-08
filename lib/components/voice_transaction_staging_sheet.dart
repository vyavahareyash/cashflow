import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/account_model.dart';
import '../models/category_model.dart';
import '../models/draft_transaction.dart';
import '../services/database_helper.dart';
import '../services/model_management_service.dart';
import '../theme/theme_constants.dart';

/// Interactive modal bottom sheet for ephemeral draft transaction review (US 3, 8, 9, 10, 18, 20).
///
/// Presents in-memory [DraftTransaction] items extracted from voice monologues,
/// displaying inline interactive chips for instant editing, visual warning badges
/// for inferred or missing fields, swipeable/dismissible cards, and Privacy Mode bullet masking.
class VoiceTransactionStagingSheet extends StatefulWidget {
  final List<DraftTransaction> drafts;
  final List<Account>? accounts;
  final List<Category>? categories;
  final bool? isPrivate;
  final Future<void> Function(List<DraftTransaction> approvedDrafts)? onCommit;
  final VoidCallback? onDismiss;
  final Future<void> Function(DraftTransaction draft)? onDiscardDraft;
  final Future<void> Function(List<DraftTransaction> drafts)? onDiscardAll;

  const VoiceTransactionStagingSheet({
    super.key,
    required this.drafts,
    this.accounts,
    this.categories,
    this.isPrivate,
    this.onCommit,
    this.onDismiss,
    this.onDiscardDraft,
    this.onDiscardAll,
  });

  /// Displays the staging sheet modal.
  static Future<List<DraftTransaction>?> show(
    BuildContext context, {
    required List<DraftTransaction> drafts,
    List<Account>? accounts,
    List<Category>? categories,
    bool? isPrivate,
    Future<void> Function(List<DraftTransaction> approvedDrafts)? onCommit,
    VoidCallback? onDismiss,
    Future<void> Function(DraftTransaction draft)? onDiscardDraft,
    Future<void> Function(List<DraftTransaction> drafts)? onDiscardAll,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    try {
      return await showModalBottomSheet<List<DraftTransaction>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
        ),
        builder: (ctx) => VoiceTransactionStagingSheet(
          drafts: drafts,
          accounts: accounts,
          categories: categories,
          isPrivate: isPrivate,
          onCommit: onCommit,
          onDismiss: onDismiss,
          onDiscardDraft: onDiscardDraft,
          onDiscardAll: onDiscardAll,
        ),
      );
    } finally {
      // US 16: Immediate model RAM deallocation on modal exit
      await ModelManagementService.instance.unloadModelsFromMemory();
    }
  }

  @override
  State<VoiceTransactionStagingSheet> createState() =>
      _VoiceTransactionStagingSheetState();
}

class _VoiceTransactionStagingSheetState
    extends State<VoiceTransactionStagingSheet> {
  late List<DraftTransaction> _drafts;
  List<Account> _accounts = [];
  List<Category> _categories = [];
  bool _isPrivate = false;
  bool _isLoading = true;
  bool _isCommitting = false;

  @override
  void initState() {
    super.initState();
    _drafts = List<DraftTransaction>.from(widget.drafts);
    unawaited(_initializeData());
  }

  Future<void> _initializeData() async {
    if (widget.isPrivate != null) {
      _isPrivate = widget.isPrivate!;
    } else {
      _isPrivate = await DatabaseHelper.instance.getPrivacyMode();
    }

    if (widget.accounts != null) {
      _accounts = widget.accounts!;
    } else {
      _accounts = await DatabaseHelper.instance.readAllAccounts();
    }

    if (widget.categories != null) {
      _categories = widget.categories!;
    } else {
      _categories = await DatabaseHelper.instance.readAllCategories();
    }

    _drafts = _drafts
        .map((d) => d.validateAgainstCategories(_categories))
        .toList();

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _dismissDraft(int index) {
    if (index >= 0 && index < _drafts.length) {
      final removed = _drafts.removeAt(index);
      setState(() {});
      final onDiscard = widget.onDiscardDraft;
      if (onDiscard != null) {
        unawaited(onDiscard(removed));
      }
    }
  }

  Future<void> _editAmount(int index, DraftTransaction draft) async {
    final controller = TextEditingController(
      text: draft.amount > 0 ? draft.amount.toStringAsFixed(2) : '',
    );

    final newAmount = await showDialog<double>(
      context: context,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
          title: const Text('Edit amount', style: AppTypography.titleLarge),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Amount',
              prefixText: '₹ ',
              border: OutlineInputBorder(
                borderRadius: AppBorderRadius.mediumBorder,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () {
                final parsed = double.tryParse(controller.text.trim());
                if (parsed != null && parsed > 0) {
                  Navigator.of(dialogCtx).pop(parsed);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (newAmount != null && mounted) {
      setState(() {
        _drafts[index] = draft.copyWith(amount: newAmount);
      });
    }
  }

  Future<void> _selectAccount(
    int index,
    DraftTransaction draft, {
    required bool isDestination,
  }) async {
    final selectedAccount = await showModalBottomSheet<Account>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppColors.darkSurface
          : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  isDestination
                      ? 'Select destination account'
                      : 'Select account',
                  style: AppTypography.titleLarge,
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _accounts.length,
                  itemBuilder: (ctx, i) {
                    final acc = _accounts[i];
                    return ListTile(
                      leading: Icon(
                        acc.isCreditCard
                            ? Icons.credit_card_rounded
                            : Icons.account_balance_rounded,
                        size: 20,
                        color: _secondaryText(sheetCtx),
                      ),
                      title: Text(acc.name, style: AppTypography.bodyMedium),
                      subtitle: Text(
                        AppFormatters.currency(
                          acc.balance,
                          isPrivate: _isPrivate,
                        ),
                        style: AppTypography.labelSmall,
                      ),
                      onTap: () => Navigator.of(sheetCtx).pop(acc),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (selectedAccount != null && mounted) {
      setState(() {
        if (isDestination) {
          _drafts[index] = draft.copyWith(
            destinationAccountId: selectedAccount.id,
          );
        } else {
          _drafts[index] = draft.copyWith(
            accountId: selectedAccount.id,
            hasUnassignedAccount: false,
          );
        }
      });
    }
  }

  Future<void> _selectCategory(int index, DraftTransaction draft) async {
    final availableCats = _categories;

    final selectedCategory = await showModalBottomSheet<Category>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppColors.darkSurface
          : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Text('Select category', style: AppTypography.titleLarge),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: availableCats.length,
                  itemBuilder: (ctx, i) {
                    final cat = availableCats[i];
                    return ListTile(
                      leading: _neutralAvatar(
                        sheetCtx,
                        Icons.category_outlined,
                      ),
                      title: Text(cat.name, style: AppTypography.bodyMedium),
                      trailing: Text(
                        _sentenceCase(cat.type),
                        style: AppTypography.labelSmall.copyWith(
                          color: _mutedText(sheetCtx),
                        ),
                      ),
                      onTap: () => Navigator.of(sheetCtx).pop(cat),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (selectedCategory != null && mounted) {
      setState(() {
        final newType = selectedCategory.isIncome ? 'income' : 'expense';
        _drafts[index] = draft.copyWith(
          categoryId: selectedCategory.id,
          type: newType,
          hasUnassignedCategory: false,
          hasCategoryMismatch: false,
        );
      });
    }
  }

  Future<void> _selectDate(int index, DraftTransaction draft) async {
    DateTime initialDate;
    try {
      initialDate = DateFormat('yyyy-MM-dd').parse(draft.date);
    } catch (_) {
      initialDate = DateTime.now();
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );

    if (picked != null && mounted) {
      setState(() {
        _drafts[index] = draft.copyWith(
          date: DateFormat('yyyy-MM-dd').format(picked),
        );
      });
    }
  }

  Future<void> _selectType(int index, DraftTransaction draft) async {
    const types = ['expense', 'income', 'transfer'];
    final selectedType = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppColors.darkSurface
          : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppBorderRadius.xlarge),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'Select transaction type',
                  style: AppTypography.titleLarge,
                ),
              ),
              const Divider(height: 1),
              ...types.map((t) {
                final isSelected = draft.type.toLowerCase() == t;
                final icon = t == 'income'
                    ? Icons.arrow_downward_rounded
                    : (t == 'transfer'
                          ? Icons.swap_horiz_rounded
                          : Icons.arrow_upward_rounded);
                return ListTile(
                  leading: _neutralAvatar(sheetCtx, icon),
                  title: Text(
                    _sentenceCase(t),
                    style: AppTypography.bodyMedium,
                  ),
                  trailing: isSelected
                      ? Icon(
                          Icons.check_rounded,
                          size: 20,
                          color: _accent(sheetCtx),
                        )
                      : null,
                  onTap: () => Navigator.of(sheetCtx).pop(t),
                );
              }),
            ],
          ),
        );
      },
    );

    if (selectedType != null && mounted) {
      setState(() {
        int? newCatId = draft.categoryId;
        if (newCatId != null) {
          final cat = _categories.where((c) => c.id == newCatId).firstOrNull;
          if (cat != null) {
            if (selectedType == 'transfer' ||
                (selectedType == 'income' && cat.isExpense) ||
                (selectedType == 'expense' && cat.isIncome)) {
              newCatId = null;
            }
          }
        }
        _drafts[index] = draft.copyWith(
          type: selectedType,
          categoryId: newCatId,
          hasUnassignedCategory: selectedType == 'expense' && newCatId == null,
          hasCategoryMismatch: false,
        );
      });
    }
  }

  Future<void> _editNote(int index, DraftTransaction draft) async {
    final controller = TextEditingController(text: draft.note);

    final newNote = await showDialog<String>(
      context: context,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
          title: const Text('Edit note', style: AppTypography.titleLarge),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Note',
              border: OutlineInputBorder(
                borderRadius: AppBorderRadius.mediumBorder,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () =>
                  Navigator.of(dialogCtx).pop(controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (newNote != null && mounted) {
      setState(() {
        _drafts[index] = draft.copyWith(note: newNote);
      });
    }
  }

  Future<void> _commitDrafts(List<DraftTransaction> draftsToCommit) async {
    setState(() => _isCommitting = true);
    try {
      if (widget.onCommit != null) {
        await widget.onCommit!(draftsToCommit);
      } else {
        await DatabaseHelper.instance.commitDraftTransactions(draftsToCommit);
      }

      if (!mounted) return;

      if (draftsToCommit.length >= _drafts.length) {
        setState(() => _isCommitting = false);
        Navigator.of(context).pop(draftsToCommit);
      } else {
        setState(() {
          _drafts.removeWhere((d) => draftsToCommit.any((c) => c.id == d.id));
          _isCommitting = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isCommitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().replaceFirst(RegExp(r'^[A-Za-z]+Error:\s*'), ''),
            ),
            backgroundColor: AppColors.danger,
          ),
        );
      }
      rethrow;
    }
  }

  bool _isDarkOf(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark;

  Color _primaryText(BuildContext ctx) =>
      _isDarkOf(ctx) ? AppColors.darkText : AppColors.gray900;

  Color _secondaryText(BuildContext ctx) =>
      _isDarkOf(ctx) ? AppColors.darkTextSecondary : AppColors.gray600;

  Color _mutedText(BuildContext ctx) =>
      _isDarkOf(ctx) ? AppColors.darkTextSecondary : AppColors.gray500;

  Color _hairline(BuildContext ctx) =>
      _isDarkOf(ctx) ? AppColors.darkBorder : AppColors.gray200;

  Color _accent(BuildContext ctx) =>
      _isDarkOf(ctx) ? AppColors.emerald400 : AppColors.emerald700;

  /// 36px raised-neutral circle holding a secondary-colored icon.
  Widget _neutralAvatar(BuildContext ctx, IconData icon) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _isDarkOf(ctx)
            ? AppColors.darkSurfaceElevated
            : AppColors.gray100,
      ),
      child: Icon(icon, size: 18, color: _secondaryText(ctx)),
    );
  }

  static String _sentenceCase(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final validDrafts = _drafts.where((d) => d.isValid).toList();
    final allValid = _drafts.isNotEmpty && _drafts.every((d) => d.isValid);
    final hasWarningItems = _drafts.any(
      (d) => d.hasUnassignedAccount || d.hasUnassignedCategory || !d.isValid,
    );
    final approveStyle = ElevatedButton.styleFrom(
      backgroundColor: _accent(context),
      foregroundColor: isDark ? AppColors.darkBg : AppColors.white,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
    );
    final spinner = SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: isDark ? AppColors.darkBg : AppColors.white,
      ),
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.md,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Drag Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBorder : AppColors.gray300,
                  borderRadius: AppBorderRadius.pillBorder,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),

            // Header Row
            Row(
              children: [
                Text(
                  'Staged transactions',
                  style: AppTypography.titleLarge.copyWith(
                    color: _primaryText(context),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '· ${_drafts.length}',
                  style: AppTypography.bodyMedium.copyWith(
                    color: _mutedText(context),
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    _isPrivate
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    color: _secondaryText(context),
                    size: 20,
                  ),
                  tooltip: _isPrivate ? 'Show amounts' : 'Hide amounts',
                  onPressed: () {
                    setState(() {
                      _isPrivate = !_isPrivate;
                    });
                  },
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: _secondaryText(context),
                  ),
                  tooltip: 'Close and discard drafts',
                  onPressed: () {
                    widget.onDismiss?.call();
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),

            if (hasWarningItems && _drafts.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.warning,
                    size: 16,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Some entries have missing or inferred fields. Tap tiles to adjust.',
                      style: AppTypography.bodySmall.copyWith(
                        color: _secondaryText(context),
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: AppSpacing.sm),

            // Main List or Empty State
            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.xxl),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_drafts.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xxl),
                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        color: _mutedText(context),
                        size: 32,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'No draft transactions remaining',
                        style: AppTypography.titleMedium.copyWith(
                          color: _primaryText(context),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'All drafts have been committed or dismissed cleanly.',
                        style: AppTypography.bodySmall.copyWith(
                          color: _secondaryText(context),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _drafts.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: _hairline(context)),
                  itemBuilder: (ctx, i) {
                    final draft = _drafts[i];
                    Widget swipeBackground(Alignment alignment) => Container(
                      alignment: alignment,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                      ),
                      color: AppColors.danger,
                      child: const Icon(
                        Icons.delete_rounded,
                        color: AppColors.white,
                        size: 20,
                      ),
                    );
                    return Dismissible(
                      key: ValueKey(draft.id),
                      direction: DismissDirection.horizontal,
                      background: swipeBackground(Alignment.centerLeft),
                      secondaryBackground: swipeBackground(
                        Alignment.centerRight,
                      ),
                      onDismissed: (_) => _dismissDraft(i),
                      child: _buildDraftCard(draft, i, isDark),
                    );
                  },
                ),
              ),

            const SizedBox(height: AppSpacing.md),

            // Batch Commit Action Footer
            if (_drafts.isNotEmpty) ...[
              Divider(height: 1, color: _hairline(context)),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                        ),
                        onPressed: () async {
                          final draftsToDiscard = List<DraftTransaction>.from(
                            _drafts,
                          );
                          setState(() => _drafts.clear());
                          if (widget.onDiscardAll != null) {
                            await widget.onDiscardAll!(draftsToDiscard);
                          }
                          widget.onDismiss?.call();
                          if (context.mounted) {
                            Navigator.of(context).pop();
                          }
                        },
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Discard all'),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  if (!allValid && validDrafts.isNotEmpty) ...[
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          style: approveStyle,
                          onPressed: _isCommitting
                              ? null
                              : () => _commitDrafts(validDrafts),
                          child: _isCommitting
                              ? spinner
                              : FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'Approve valid (${validDrafts.length})',
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        style: approveStyle,
                        onPressed: (allValid && !_isCommitting)
                            ? () => _commitDrafts(_drafts)
                            : null,
                        child: _isCommitting
                            ? spinner
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('Approve all (${_drafts.length})'),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDraftCard(DraftTransaction draft, int index, bool isDark) {
    Account? account;
    if (draft.accountId != null) {
      account = _accounts.where((a) => a.id == draft.accountId).firstOrNull;
    }

    Account? destinationAccount;
    if (draft.destinationAccountId != null) {
      destinationAccount = _accounts
          .where((a) => a.id == draft.destinationAccountId)
          .firstOrNull;
    }

    Category? category;
    if (draft.categoryId != null) {
      category = _categories.where((c) => c.id == draft.categoryId).firstOrNull;
    }

    final isCategoryTypeMismatch =
        category != null &&
        ((draft.isIncome && category.isExpense) ||
            (draft.isExpense && category.isIncome) ||
            (draft.isTransfer));

    final primaryText = _primaryText(context);
    final mutedText = _mutedText(context);

    return Container(
      // Opaque so the swipe-to-dismiss background doesn't show through.
      color: isDark ? AppColors.darkSurface : AppColors.white,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: note left, amount + dismiss right
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Note title (tap to edit)
              Expanded(
                child: GestureDetector(
                  onTap: () => _editNote(index, draft),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          draft.note.isNotEmpty
                              ? draft.note
                              : (draft.rawSpeech ?? 'Untitled draft'),
                          style: AppTypography.bodyLarge.copyWith(
                            fontWeight: FontWeight.w500,
                            color: primaryText,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Icon(Icons.edit_outlined, size: 16, color: mutedText),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),

              // Amount (tap to edit)
              GestureDetector(
                onTap: () => _editAmount(index, draft),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppFormatters.currency(
                        draft.amount,
                        isPrivate: _isPrivate,
                      ),
                      style: AppTypography.titleMedium.copyWith(
                        color: draft.isIncome ? AppColors.success : primaryText,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Icon(Icons.edit_outlined, size: 16, color: mutedText),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),

              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: mutedText,
                tooltip: 'Dismiss',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _dismissDraft(index),
              ),
            ],
          ),

          // Warnings and validation errors (US 8)
          if (draft.hasUnassignedAccount) ...[
            const SizedBox(height: AppSpacing.xs),
            _buildWarningBadge(
              'Default account inferred: review account',
              isDark,
            ),
          ],
          if (draft.hasUnassignedCategory) ...[
            const SizedBox(height: AppSpacing.xs),
            _buildWarningBadge('Unassigned category: tap to pick', isDark),
          ],
          if (draft.amount <= 0) ...[
            const SizedBox(height: AppSpacing.xs),
            _buildWarningBadge(
              'Missing or invalid amount',
              isDark,
              isError: true,
            ),
          ],
          if (draft.isTransfer && draft.destinationAccountId == null) ...[
            const SizedBox(height: AppSpacing.xs),
            _buildWarningBadge('Select destination account', isDark),
          ],
          if (isCategoryTypeMismatch || draft.hasCategoryMismatch) ...[
            const SizedBox(height: AppSpacing.xs),
            _buildWarningBadge(
              category != null
                  ? 'Category "${category.name}" (${category.type}) does not match ${draft.type} type'
                  : 'Invalid category for ${draft.type} transaction',
              isDark,
              isError: true,
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          // 2x2 field tiles
          // Row 1: Account | Category / Destination
          Row(
            children: [
              _buildGridTile(
                label: 'Account',
                value: account?.name ?? 'Select account',
                icon: account?.isCreditCard == true
                    ? Icons.credit_card_rounded
                    : Icons.account_balance_wallet_outlined,
                isWarning: draft.hasUnassignedAccount,
                isDark: isDark,
                onTap: () => _selectAccount(index, draft, isDestination: false),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (draft.isTransfer)
                _buildGridTile(
                  label: 'Destination',
                  value: destinationAccount != null
                      ? destinationAccount.name
                      : 'Select destination',
                  icon: Icons.arrow_forward_rounded,
                  isWarning: destinationAccount == null,
                  isDark: isDark,
                  onTap: () =>
                      _selectAccount(index, draft, isDestination: true),
                )
              else
                _buildGridTile(
                  label: 'Category',
                  value: category != null
                      ? category.name
                      : (draft.isIncome ? 'Income' : 'Select category'),
                  icon: Icons.category_outlined,
                  isWarning: draft.hasUnassignedCategory,
                  isDark: isDark,
                  onTap: () => _selectCategory(index, draft),
                ),
            ],
          ),

          const SizedBox(height: AppSpacing.sm),

          // Row 2: Date | Type
          Row(
            children: [
              _buildGridTile(
                label: 'Date',
                value: draft.date.isNotEmpty ? draft.date : 'Select date',
                icon: Icons.calendar_today_outlined,
                isDark: isDark,
                onTap: () => _selectDate(index, draft),
              ),
              const SizedBox(width: AppSpacing.sm),
              _buildGridTile(
                label: 'Type',
                value: _sentenceCase(draft.type),
                icon: draft.isIncome
                    ? Icons.arrow_downward_rounded
                    : (draft.isTransfer
                          ? Icons.swap_horiz_rounded
                          : Icons.arrow_upward_rounded),
                isDark: isDark,
                onTap: () => _selectType(index, draft),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWarningBadge(
    String message,
    bool isDark, {
    bool isError = false,
  }) {
    final color = isError ? AppColors.danger : AppColors.warning;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xxs),
          child: Icon(
            isError ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
            size: 16,
            color: color,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            message,
            style: AppTypography.bodySmall.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  Widget _buildGridTile({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
    required bool isDark,
    bool isWarning = false,
  }) {
    final mutedText = _mutedText(context);

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppBorderRadius.smallBorder,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray50,
              borderRadius: AppBorderRadius.smallBorder,
              border: Border.all(
                color: isWarning ? AppColors.warning : _hairline(context),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 16, color: mutedText),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        label,
                        style: AppTypography.labelSmall.copyWith(
                          color: mutedText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  value,
                  style: AppTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w500,
                    color: _primaryText(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
