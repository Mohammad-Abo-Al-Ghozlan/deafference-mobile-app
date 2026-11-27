import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../core/config.dart';
import '../../core/icons.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/tokens.dart';
import '../../data/library/library_repository.dart';
import '../../data/settings/settings_controller.dart';
import '../../ui/dfx_button.dart';
import '../../ui/status_widgets.dart';
import '../diagnostics/diagnostics_screen.dart';

/// Status line for the library section and the counter banner.
String librarySyncText(AppStrings strings, LibraryRepository library) {
  final version = library.release?.manifest.version;
  switch (library.state) {
    case SyncState.checking:
      return strings.syncChecking;
    case SyncState.upToDate:
      return strings.syncUpToDate;
    case SyncState.installed:
      return version == null ? strings.syncUpToDate : strings.syncInstalled(version);
    case SyncState.notPublished:
      return strings.syncNotPublished;
    case SyncState.offline:
      return strings.syncOffline(version);
    case SyncState.needsAppUpdate:
      return strings.syncNeedsAppUpdate;
    case SyncState.storageFull:
      return strings.syncStorageFull;
    case SyncState.damaged:
      return strings.syncDamaged;
    case SyncState.failed:
      return strings.syncFailed;
    case SyncState.idle:
    case SyncState.notConfigured:
      return strings.lastChecked(library.lastChecked);
  }
}

StatusTone librarySyncTone(SyncState state) => switch (state) {
      SyncState.checking => StatusTone.progress,
      SyncState.needsAppUpdate || SyncState.storageFull || SyncState.offline => StatusTone.warning,
      SyncState.damaged || SyncState.failed => StatusTone.error,
      _ => StatusTone.info,
    };

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final settings = services.settings;
    final library = services.library;
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[settings, library]),
      builder: (context, _) {
        final palette = DfxPalette.of(context);
        final muted = theme.textTheme.bodyMedium!.copyWith(color: palette.muted);
        return ListView(
          padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.l, DfxSpace.l, DfxSpace.xxl),
          children: <Widget>[
            SectionLabel(strings.settingsLanguage),
            const SizedBox(height: DfxSpace.s),
            SegmentedButton<AppLanguage>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<AppLanguage>>[
                ButtonSegment<AppLanguage>(value: AppLanguage.en, label: Text(AppStrings.englishName)),
                ButtonSegment<AppLanguage>(value: AppLanguage.ar, label: Text(AppStrings.arabicName)),
              ],
              selected: <AppLanguage>{settings.language},
              onSelectionChanged: (selection) => settings.setLanguage(selection.first),
            ),
            const SizedBox(height: DfxSpace.xl),
            SectionLabel(strings.settingsSpeed),
            const SizedBox(height: DfxSpace.s),
            SegmentedButton<SigningSpeed>(
              showSelectedIcon: false,
              segments: <ButtonSegment<SigningSpeed>>[
                ButtonSegment<SigningSpeed>(value: SigningSpeed.normal, label: Text(strings.speedNormal)),
                ButtonSegment<SigningSpeed>(value: SigningSpeed.slow, label: Text(strings.speedSlow)),
              ],
              selected: <SigningSpeed>{settings.speed},
              onSelectionChanged: (selection) => settings.setSpeed(selection.first),
            ),
            const SizedBox(height: DfxSpace.m),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: settings.reducedMotion,
              onChanged: settings.setReducedMotion,
              title: Text(strings.settingsReduceMotion, style: theme.textTheme.bodyLarge),
              subtitle: Text(strings.settingsReduceMotionSub, style: muted),
            ),
            const SizedBox(height: DfxSpace.xl),
            SectionLabel(strings.settingsLibrary),
            const SizedBox(height: DfxSpace.s),
            StatusBanner(tone: librarySyncTone(library.state), message: librarySyncText(strings, library)),
            const SizedBox(height: DfxSpace.s),
            if (library.updatesConfigured) ...<Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.autoUpdate,
                onChanged: settings.setAutoUpdate,
                title: Text(strings.autoUpdates, style: theme.textTheme.bodyLarge),
                subtitle: Text(strings.autoUpdatesSub, style: muted),
              ),
              Text(strings.lastChecked(library.lastChecked), style: muted),
              const SizedBox(height: DfxSpace.m),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DfxButton(
                  label: strings.checkNow,
                  icon: AppIcons.sync,
                  variant: DfxButtonVariant.secondary,
                  loading: library.syncing,
                  onPressed: library.syncing ? null : () => unawaited(library.sync()),
                ),
              ),
            ] else
              Text(strings.updatesNotConfigured, style: muted),
            const SizedBox(height: DfxSpace.xl),
            SectionLabel(strings.settingsPrivacy),
            const SizedBox(height: DfxSpace.s),
            Text(strings.privacyBody, style: theme.textTheme.bodyMedium),
            const SizedBox(height: DfxSpace.xl),
            SectionLabel(strings.settingsAbout),
            const SizedBox(height: DfxSpace.s),
            Text('${strings.versionLabel} ${AppConfig.appVersion}', style: muted),
            const SizedBox(height: DfxSpace.s),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(AppIcons.licences),
              title: Text(strings.licences),
              onTap: () => showLicensePage(
                context: context,
                applicationName: strings.appTitle,
                applicationVersion: AppConfig.appVersion,
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(AppIcons.diagnostics),
              title: Text(strings.diagnostics),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DiagnosticsScreen()),
              ),
            ),
          ],
        );
      },
    );
  }
}
