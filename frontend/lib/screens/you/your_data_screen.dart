import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../providers/auth_provider.dart'
    show authServiceProviderAsync, authStateProvider;
import '../../providers/billing_provider.dart';
import '../../providers/calendar_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart' show appDatabaseProvider;
import '../../repositories/account_repository.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/auth_service.dart' show DataExportUnsupported;
import '../../services/product_events.dart';
import '../../services/scan/ocr_training_data_service.dart';
import '../../theme/spacing.dart';
import '../../utils/active_group_context.dart';
import '../../utils/calendar_export_window.dart';
import '../../utils/friendly_error.dart';
import '../scanner/document_photo_reader.dart' show canReadDocumentPhotos;
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/settings_list.dart';
import 'account_leaving.dart';
import 'delete_account_body.dart';

/// Your data (/you/data): what you can take with you, what you share with
/// mitlist, the on-device OCR training, and deleting the account. Looked up
/// rarely, so it sits one row away from You instead of filling it.
class YourDataScreen extends ConsumerStatefulWidget {
  const YourDataScreen({super.key});

  @override
  ConsumerState<YourDataScreen> createState() => _YourDataScreenState();
}

class _YourDataScreenState extends ConsumerState<YourDataScreen> {
  final OcrTrainingDataService _ocrTrainingData = OcrTrainingDataService();
  String? _userId;
  bool _isExporting = false;
  bool _isDeleting = false;
  bool _ocrTrainingEnabled = false;
  bool _isOcrTrainingBusy = false;
  int _ocrTrainingSamples = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final userId = auth.cachedMe?.id ?? (await auth.getMe()).id;
      if (!mounted) return;
      setState(() => _userId = userId);
      final enabled = await _ocrTrainingData.isEnabled(userId);
      final samples = await _ocrTrainingData.sampleCount(userId);
      if (!mounted) return;
      setState(() {
        _ocrTrainingEnabled = enabled;
        _ocrTrainingSamples = samples;
      });
    } catch (_) {
      // Exports and deletion work without the profile; OCR training waits.
    }
  }

  List<Group> get _households =>
      ref.watch(cachedGroupsProvider).valueOrNull ?? const [];

  /// The household the expense and calendar exports are of.
  String? get _activeHouseholdId =>
      resolveActiveGroupId(_households, ref.watch(currentGroupIdProvider));

  void _toastError(Object e) {
    if (!mounted) return;
    AppToast.error(
        context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
  }

  /// Runs one export, one at a time.
  Future<void> _export(Future<void> Function() run) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      await run();
    } on DataExportUnsupported {
      if (!mounted) return;
      AppToast.info(
          context, AppLocalizations.of(context)!.accountExportUnsupported);
    } catch (e) {
      _toastError(e);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  /// Hands a text file to the share sheet, or downloads it on the web: built
  /// from memory, so it needs no temporary directory (the web has none).
  Future<void> _shareTextFile(String text, String name, String mime) {
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(utf8.encode(text), mimeType: mime, name: name),
        ],
        fileNameOverrides: [name],
      ),
    );
  }

  /// Everything the person may take with them, from the server, as one JSON
  /// file: their account and what is tied to it, and each household's
  /// content as they see it.
  Future<void> _exportEverything() => _export(() async {
        final authService = await ref.read(authServiceProviderAsync.future);
        final json = await authService.exportMyData();
        await _shareTextFile(json, 'mitlist_export.json', 'application/json');
      });

  Future<void> _exportExpenses(String groupId, String format) =>
      _export(() async {
        final financeService =
            await ref.read(financeServiceProviderAsync.future);
        if (format == 'csv') {
          final csv = await financeService.exportExpensesCsv(groupId);
          await _shareTextFile(csv, 'mitlist_expenses.csv', 'text/csv');
          return;
        }
        final expenses = await financeService.exportExpensesJson(groupId);
        final json = const JsonEncoder.withIndent('  ')
            .convert(expenses.map((e) => e.toJson()).toList());
        await _shareTextFile(json, 'mitlist_expenses.json', 'application/json');
      });

  Future<void> _copyExpensesJson(String groupId) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final financeService = await ref.read(financeServiceProviderAsync.future);
      final expenses = await financeService.exportExpensesJson(groupId);
      final json = const JsonEncoder.withIndent('  ')
          .convert(expenses.map((e) => e.toJson()).toList());
      await Clipboard.setData(ClipboardData(text: json));
      if (!mounted) return;
      AppToast.success(context, l10n.accountJSONCopied);
    } catch (e) {
      _toastError(e);
    }
  }

  Future<void> _exportCalendar(String groupId) => _export(() async {
        final calendarService =
            await ref.read(calendarServiceProviderAsync.future);
        // A broad window so the export is useful: a year around today.
        final (:from, :to) = calendarExportWindow(DateTime.now());
        final ics = await calendarService.exportIcal(groupId, from, to);
        await _shareTextFile(ics, 'mitlist_calendar.ics', 'text/calendar');
      });

  Future<void> _setProductEvents(bool on) async {
    await ProductEvents.instance.setConsent(on);
    if (mounted) setState(() {});
  }

  Future<void> _setOcrTrainingEnabled(bool enabled) async {
    final userId = _userId;
    if (userId == null || _isOcrTrainingBusy) return;
    setState(() => _isOcrTrainingBusy = true);
    try {
      await _ocrTrainingData.setEnabled(userId, enabled);
      if (mounted) setState(() => _ocrTrainingEnabled = enabled);
    } catch (e) {
      _toastError(e);
    } finally {
      if (mounted) setState(() => _isOcrTrainingBusy = false);
    }
  }

  Future<void> _exportOcrTrainingData() async {
    final userId = _userId;
    if (userId == null || _isOcrTrainingBusy) return;
    setState(() => _isOcrTrainingBusy = true);
    try {
      final archive = await _ocrTrainingData.exportArchive(userId);
      if (!mounted) return;
      if (archive == null) {
        AppToast.info(context,
            AppLocalizations.of(context)!.accountOcrTrainingExportEmpty);
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(archive.path, mimeType: 'application/zip')],
        ),
      );
    } catch (e) {
      _toastError(e);
    } finally {
      if (mounted) setState(() => _isOcrTrainingBusy = false);
    }
  }

  Future<void> _clearOcrTrainingData() async {
    final userId = _userId;
    if (userId == null || _isOcrTrainingBusy) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.accountOcrTrainingClearTitle,
      body: Text(l10n.accountOcrTrainingClearBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isOcrTrainingBusy = true);
    try {
      await _ocrTrainingData.clear(userId);
      if (!mounted) return;
      setState(() {
        _ocrTrainingEnabled = false;
        _ocrTrainingSamples = 0;
      });
    } finally {
      if (mounted) setState(() => _isOcrTrainingBusy = false);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    if (_isDeleting) return;
    _isDeleting = true;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.accountDeleteAccount,
      body: DeleteAccountBody(
        subscription: ref.read(billingStatusProvider).valueOrNull?.subscription,
      ),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) {
      _isDeleting = false;
      return;
    }
    try {
      if (!await outboxLetsAccountGo(context, ref, deleting: true)) {
        _isDeleting = false;
        return;
      }
      if (_userId != null) await _ocrTrainingData.clear(_userId!);
    } catch (_) {}
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      await authService.deleteMe();
      // The account is gone, and its queued changes with it.
      await AccountRepository.discardQueued(ref.read(appDatabaseProvider));
      await ref.read(appDatabaseProvider).clearAllUserData();
      ref.read(authStateProvider.notifier).state = false;
      unawaited(ref.read(currentGroupIdProvider.notifier).set(null));
      ref.invalidate(cachedGroupsProvider);
      if (!mounted) return;
      context.goNamed('welcome');
    } catch (e) {
      _toastError(e);
    } finally {
      _isDeleting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final events = ProductEvents.instance;
    final groupId = _activeHouseholdId;
    final busy = _isExporting;
    final ocrBusy = _userId == null || _isOcrTrainingBusy;
    const download = AppIcon(name: 'arrowDownTray');

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.accountYourDataTitle,
        showStandardActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        children: [
          // Everything the person may take with them; the household's
          // expenses and calendar only with a household.
          SettingsSection(
            title: l10n.accountExportRow,
            children: [
              SettingsRow(
                icon: download,
                label: l10n.accountExportEverything,
                onTap: busy ? null : _exportEverything,
              ),
              if (groupId != null) ...[
                SettingsRow(
                  icon: download,
                  label: l10n.accountExportCSV,
                  onTap: busy ? null : () => _exportExpenses(groupId, 'csv'),
                ),
                SettingsRow(
                  icon: download,
                  label: l10n.accountShareJSON,
                  onTap: busy ? null : () => _exportExpenses(groupId, 'json'),
                ),
                SettingsRow(
                  icon: const AppIcon(name: 'copy'),
                  label: l10n.accountCopyJSON,
                  onTap: () => _copyExpensesJson(groupId),
                ),
                SettingsRow(
                  icon: download,
                  label: l10n.accountExportCalendar,
                  onTap: busy ? null : () => _exportCalendar(groupId),
                ),
              ],
            ],
          ),
          // Off until the person turns it on (D-25); only offered by a build
          // that can send them.
          if (events.isAvailable && _userId != null) ...[
            const SizedBox(height: MitlistSpacing.lg),
            SettingsSection(
              children: [
                SettingsRow(
                  icon: const AppIcon(name: 'chartBar'),
                  label: l10n.accountProductEventsTitle,
                  subtitle: l10n.accountProductEventsBody,
                  subtitleLines: 4,
                  onTap: () => _setProductEvents(!events.consented),
                  trailing: Switch.adaptive(
                    value: events.consented,
                    onChanged: _setProductEvents,
                  ),
                ),
              ],
            ),
          ],
          // Only where the app reads photos at all: not in a browser.
          if (canReadDocumentPhotos) ...[
            const SizedBox(height: MitlistSpacing.lg),
            SettingsSection(
              title: l10n.accountAdvancedRow,
              children: [
                SettingsRow(
                  icon: const AppIcon(name: 'documentScanner'),
                  label: l10n.accountOcrTrainingTitle,
                  subtitle: l10n.accountOcrTrainingDescription,
                  subtitleLines: 3,
                  onTap: ocrBusy
                      ? null
                      : () => _setOcrTrainingEnabled(!_ocrTrainingEnabled),
                  trailing: Switch.adaptive(
                    value: _ocrTrainingEnabled,
                    onChanged: ocrBusy ? null : _setOcrTrainingEnabled,
                  ),
                ),
                SettingsRow(
                  icon: download,
                  label: l10n.accountOcrTrainingExport,
                  subtitle: l10n.accountOcrTrainingSamples(_ocrTrainingSamples),
                  onTap: _isOcrTrainingBusy || _ocrTrainingSamples == 0
                      ? null
                      : _exportOcrTrainingData,
                ),
                if (_ocrTrainingSamples > 0)
                  SettingsRow(
                    icon: const AppIcon(name: 'trashOutline'),
                    label: l10n.accountOcrTrainingClear,
                    onTap: _isOcrTrainingBusy ? null : _clearOcrTrainingData,
                  ),
              ],
            ),
          ],
          const SizedBox(height: MitlistSpacing.xl),
          // Where app stores ask for it: the account's own data, the last
          // thing on the page.
          SizedBox(
            width: double.infinity,
            child: AppButton(
              text: l10n.accountDeleteAccountButton,
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.error,
              size: AppButtonSize.lg,
              onPressed: _confirmDeleteAccount,
            ),
          ),
        ],
      ),
    );
  }
}
