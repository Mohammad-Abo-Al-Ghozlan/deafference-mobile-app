import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../core/icons.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/tokens.dart';
import '../../data/settings/settings_controller.dart';
import '../../domain/library/manifest.dart';
import '../../domain/matching/matcher.dart';
import '../../domain/matching/normalize.dart';
import '../../player/player_protocol.dart';
import '../../ui/status_widgets.dart';
import '../counter/counter_controller.dart';

/// Sector order on the phrasebook; unknown sectors follow in name order.
const List<String> kSectorOrder = <String>['healthcare', 'pharmacy', 'government', 'transport', 'banking', 'general'];

class PhrasebookScreen extends StatefulWidget {
  const PhrasebookScreen({super.key});

  @override
  State<PhrasebookScreen> createState() => _PhrasebookScreenState();
}

class _PhrasebookScreenState extends State<PhrasebookScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final strings = AppStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[services.library, services.player, services.counter, services.settings]),
      builder: (context, _) {
        final release = services.library.release;
        final palette = DfxPalette.of(context);
        final search = Padding(
          padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.m, DfxSpace.l, DfxSpace.s),
          child: TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: release != null ? strings.searchPhrases : strings.searchWords,
              prefixIcon: const Icon(AppIcons.search),
              filled: true,
              fillColor: palette.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DfxRadius.input),
                borderSide: BorderSide(color: palette.hairline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DfxRadius.input),
                borderSide: BorderSide(color: palette.hairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DfxRadius.input),
                borderSide: const BorderSide(color: DfxColors.signal, width: 2),
              ),
            ),
          ),
        );
        if (release != null) {
          return _ReleaseList(header: search, phrases: release.manifest.phrases, query: _query, disclaimer: release.manifest.disclaimer);
        }
        return _PrototypeWords(header: search, words: services.player.libraryWords, query: _query);
      },
    );
  }
}

class _ReleaseList extends StatelessWidget {
  const _ReleaseList({required this.header, required this.phrases, required this.query, required this.disclaimer});

  final Widget header;
  final List<ReleasePhrase> phrases;
  final String query;
  final String disclaimer;

  bool _matches(ReleasePhrase phrase, String needle) {
    if (needle.isEmpty) return true;
    for (final language in MatchLanguage.values) {
      for (final text in phrase.searchTexts(language)) {
        if (normalizeText(text).contains(needle)) return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final palette = DfxPalette.of(context);
    final needle = normalizeText(query);
    final visible = phrases.where((p) => _matches(p, needle)).toList();
    final ui = services.settings.language == AppLanguage.ar ? MatchLanguage.ar : MatchLanguage.en;

    final groups = <String, List<ReleasePhrase>>{};
    final emergency = visible.where((p) => p.emergency).toList();
    for (final phrase in visible.where((p) => !p.emergency)) {
      groups.putIfAbsent(phrase.sector, () => <ReleasePhrase>[]).add(phrase);
    }
    final sectors = groups.keys.toList()
      ..sort((a, b) {
        final ia = kSectorOrder.indexOf(a);
        final ib = kSectorOrder.indexOf(b);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.compareTo(b);
      });

    final result = services.counter.result;
    final playback = services.player.playback;
    String? playingId;
    if (result is PhraseResult && playback.requestId == result.requestId && playback.playing) playingId = result.phrase.id;

    Widget tile(ReleasePhrase phrase) => PhraseTile(
          title: phrase.text.of(ui),
          subtitle: phrase.text.of(ui == MatchLanguage.ar ? MatchLanguage.en : MatchLanguage.ar),
          subtitleDirection: ui == MatchLanguage.ar ? TextDirection.ltr : TextDirection.rtl,
          emergency: phrase.emergency,
          tags: <Widget>[
            if (playingId == phrase.id) TagChip(label: strings.playingTag, icon: AppIcons.resume, strong: true),
            if (!phrase.playable) TagChip(label: strings.captionsOnlyTag, icon: AppIcons.captions),
          ],
          onTap: () => services.counter.playPhrase(phrase),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: DfxSpace.xxl),
      children: <Widget>[
        header,
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.all(DfxSpace.xl),
            child: Text(strings.noResults, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted)),
          ),
        if (emergency.isNotEmpty) ...<Widget>[
          _SectionHeader(text: strings.emergency, icon: AppIcons.emergency),
          for (final phrase in emergency) tile(phrase),
        ],
        for (final sector in sectors) ...<Widget>[
          _SectionHeader(text: strings.sector(sector)),
          for (final phrase in groups[sector]!) tile(phrase),
        ],
        if (disclaimer.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.xl, DfxSpace.l, 0),
            child: Text(disclaimer, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted), textDirection: TextDirection.ltr),
          ),
      ],
    );
  }
}

class _PrototypeWords extends StatelessWidget {
  const _PrototypeWords({required this.header, required this.words, required this.query});

  final Widget header;
  final List<WordInfo> words;
  final String query;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final palette = DfxPalette.of(context);
    final needle = query.trim().toLowerCase();
    final visible = needle.isEmpty ? words : words.where((w) => w.label.toLowerCase().contains(needle)).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: DfxSpace.xxl),
      children: <Widget>[
        header,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: DfxSpace.l, vertical: DfxSpace.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              PrototypeBadge(label: strings.prototypeBadge),
              const SizedBox(height: DfxSpace.s),
              Text(strings.prototypeNote, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted)),
              const SizedBox(height: DfxSpace.l),
              SectionLabel(strings.prototypeWordsTitle),
              const SizedBox(height: DfxSpace.s),
              if (visible.isEmpty)
                Text(strings.noResults, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted))
              else
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Wrap(
                    spacing: DfxSpace.s,
                    runSpacing: DfxSpace.s,
                    children: <Widget>[
                      for (final word in visible) _WordButton(label: word.label, onPressed: () => services.counter.playPrototypeWord(word)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WordButton extends StatelessWidget {
  const _WordButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    return Material(
      color: palette.surface,
      shape: StadiumBorder(side: BorderSide(color: palette.hairline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DfxTarget.min, minWidth: DfxTarget.min),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DfxSpace.l),
            child: Center(widthFactor: 1, child: Text(label, style: Theme.of(context).textTheme.labelLarge)),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.xl, DfxSpace.l, DfxSpace.s),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 18, color: palette.accentText),
            const SizedBox(width: DfxSpace.s),
          ],
          SectionLabel(text),
        ],
      ),
    );
  }
}

/// One phrase: text in the app language, the other language beneath, tags at the end.
class PhraseTile extends StatelessWidget {
  const PhraseTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.subtitleDirection,
    required this.onTap,
    this.emergency = false,
    this.tags = const <Widget>[],
  });

  final String title;
  final String subtitle;
  final TextDirection subtitleDirection;
  final VoidCallback onTap;
  final bool emergency;
  final List<Widget> tags;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DfxTarget.primary),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DfxSpace.l, vertical: DfxSpace.m),
          child: Row(
            children: <Widget>[
              if (emergency) ...<Widget>[
                Icon(AppIcons.emergency, size: 20, color: palette.error),
                const SizedBox(width: DfxSpace.m),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: theme.textTheme.bodyLarge),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted), textDirection: subtitleDirection),
                    if (tags.isNotEmpty) ...<Widget>[
                      const SizedBox(height: DfxSpace.s),
                      Wrap(spacing: DfxSpace.s, runSpacing: DfxSpace.xs, children: tags),
                    ],
                  ],
                ),
              ),
              Icon(AppIcons.send, size: 20, color: palette.quiet),
            ],
          ),
        ),
      ),
    );
  }
}
