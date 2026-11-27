import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_scope.dart';
import '../../core/icons.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/tokens.dart';
import '../../ui/dfx_button.dart';
import '../../ui/status_widgets.dart';

/// Local diagnostics (review decision E2): versions, release, runtime health and the last 50
/// errors. The report is copied only when the person taps the button, and never holds what was
/// said, typed or signed.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  bool _copied = false;

  Future<void> _copy(String report) async {
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final diagnostics = AppScope.of(context).diagnostics;
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(strings.diagnostics)),
      body: ListenableBuilder(
        listenable: diagnostics,
        builder: (context, _) {
          final palette = DfxPalette.of(context);
          final facts = diagnostics.facts;
          final entries = diagnostics.entries;
          return ListView(
            padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.m, DfxSpace.l, DfxSpace.xxl),
            children: <Widget>[
              Text(strings.diagnosticsIntro, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted)),
              const SizedBox(height: DfxSpace.l),
              Wrap(
                spacing: DfxSpace.s,
                runSpacing: DfxSpace.s,
                children: <Widget>[
                  DfxButton(
                    label: _copied ? strings.copied : strings.copyReport,
                    icon: _copied ? AppIcons.check : AppIcons.copy,
                    onPressed: () => _copy(diagnostics.report()),
                  ),
                  DfxButton(
                    label: strings.clearLog,
                    variant: DfxButtonVariant.secondary,
                    onPressed: entries.isEmpty ? null : diagnostics.clear,
                  ),
                ],
              ),
              const SizedBox(height: DfxSpace.xl),
              SectionLabel(strings.systemFacts),
              const SizedBox(height: DfxSpace.s),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final fact in facts.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: SelectableText('${fact.key}: ${fact.value}', style: theme.textTheme.bodySmall),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: DfxSpace.xl),
              SectionLabel(strings.recentErrors),
              const SizedBox(height: DfxSpace.s),
              if (entries.isEmpty)
                Text(strings.noErrors, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted))
              else
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final entry in entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(entry.format(), style: theme.textTheme.bodySmall),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
