import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_scope.dart';
import 'core/icons.dart';
import 'core/l10n/strings.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/tokens.dart';
import 'data/settings/settings_controller.dart';
import 'domain/matching/matcher.dart';
import 'features/camera/camera_screen.dart';
import 'features/counter/counter_controller.dart';
import 'features/counter/counter_screen.dart';
import 'features/phrasebook/phrasebook_screen.dart';
import 'features/settings/settings_screen.dart';
import 'player/player_controller.dart';
import 'player/player_protocol.dart';
import 'player/player_view.dart';
import 'ui/status_widgets.dart';

/// Root: theme, locale (English or Arabic, RTL handled by Flutter), reduced motion folded into
/// MediaQuery, and app lifecycle (mic and camera stop in the background: review decision E4).
class DeafferenceApp extends StatefulWidget {
  const DeafferenceApp({super.key, required this.services});

  final AppServices services;

  @override
  State<DeafferenceApp> createState() => _DeafferenceAppState();
}

class _DeafferenceAppState extends State<DeafferenceApp> {
  late final AppLifecycleListener _lifecycle;

  AppServices get _services => widget.services;

  @override
  void initState() {
    super.initState();
    _services.settings.addListener(_applySettings);
    _applySettings();
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
  }

  void _applySettings() {
    final settings = _services.settings;
    _services.player
      ..setRate(settings.speed.rate)
      ..setReducedMotion(settings.reducedMotion);
  }

  void _onHide() {
    _services.counter.onAppHidden();
    _services.player.onAppHidden();
    unawaited(_services.speechOutput.stop());
  }

  void _onShow() {
    _services.counter.onAppVisible();
    _services.player.onAppVisible();
    unawaited(_services.library.maybeAutoSync());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _services.settings.removeListener(_applySettings);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    return AppScope(
      services: _services,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final arabic = settings.language == AppLanguage.ar;
          return MaterialApp(
            title: 'Deafference',
            debugShowCheckedModeBanner: false,
            locale: Locale(settings.language.name),
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<Object>>[
              AppStrings.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: buildTheme(brightness: Brightness.light, arabic: arabic),
            darkTheme: buildTheme(brightness: Brightness.dark, arabic: arabic),
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(disableAnimations: media.disableAnimations || settings.reducedMotion),
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: const HomeShell(),
          );
        },
      ),
    );
  }
}

enum ShellTab { counter, phrasebook, signToMe, settings }

/// Four tabs around one persistent signer. The stage keeps a fixed place in the tree (a Flex
/// whose direction follows the window), so the web view is never rebuilt by layout changes; the
/// settings tab covers it and the visitor view enlarges it.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final GlobalKey _stageKey = GlobalKey(debugLabel: 'stage');
  ShellTab _tab = ShellTab.counter;
  bool _visitor = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    AppScope.of(context).player.setAppearance(
          stage: dark ? StageColors.dark : StageColors.light,
          background: DfxPalette.of(context).page,
        );
  }

  void _select(ShellTab tab) {
    if (tab == _tab) return;
    final player = AppScope.of(context).player;
    if (_tab == ShellTab.signToMe) {
      player.stopCamera();
      player.showSurface(PlayerSurface.avatar);
    }
    setState(() => _tab = tab);
  }

  void _setVisitor(bool value) {
    if (_visitor == value) return;
    if (value) {
      final player = AppScope.of(context).player;
      player.stopCamera();
      player.showSurface(PlayerSurface.avatar);
    }
    setState(() => _visitor = value);
  }

  /// About 42% of the height, at least 220, never more than 60% (the content needs room).
  double _stageHeight(double available) => math.min(math.max(available * 0.42, 220.0), math.min(520.0, available * 0.6));

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final palette = DfxPalette.of(context);
    final settingsOpen = _tab == ShellTab.settings && !_visitor;
    return PopScope<Object?>(
      canPop: !_visitor && _tab == ShellTab.counter,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _visitor) return;
        _select(ShellTab.counter);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: _visitor,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontal = constraints.maxWidth >= 840 && !_visitor;
              final double extent;
              if (_visitor) {
                extent = constraints.maxHeight * 0.72;
              } else if (horizontal) {
                extent = constraints.maxWidth * 0.42;
              } else {
                extent = _stageHeight(constraints.maxHeight);
              }
              final stage = KeyedSubtree(
                key: _stageKey,
                child: StageArea(visitor: _visitor, onVisitor: () => _setVisitor(true)),
              );
              // One IndexedStack for everything, so typed text and scroll positions survive the
              // visitor view and tab changes.
              final content = IndexedStack(
                index: _visitor
                    ? 3
                    : switch (_tab) {
                        ShellTab.counter || ShellTab.settings => 0,
                        ShellTab.phrasebook => 1,
                        ShellTab.signToMe => 2,
                      },
                children: <Widget>[
                  CounterScreen(onOpenPhrasebook: () => _select(ShellTab.phrasebook)),
                  const PhrasebookScreen(),
                  const CameraScreen(),
                  const VisitorCaptions(),
                ],
              );
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Flex(
                    direction: horizontal ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        width: horizontal ? extent : null,
                        height: horizontal ? null : extent,
                        child: Offstage(offstage: settingsOpen, child: stage),
                      ),
                      Expanded(child: content),
                    ],
                  ),
                  if (settingsOpen) Positioned.fill(child: ColoredBox(color: palette.page, child: const SettingsScreen())),
                  if (_visitor)
                    Positioned.fill(
                      child: Semantics(
                        label: strings.visitorExitHint,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onLongPress: () => _setVisitor(false),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        bottomNavigationBar: _visitor
            ? null
            : NavigationBar(
                selectedIndex: _tab.index,
                onDestinationSelected: (index) => _select(ShellTab.values[index]),
                destinations: <NavigationDestination>[
                  NavigationDestination(icon: const Icon(AppIcons.counter), label: strings.tabCounter),
                  NavigationDestination(icon: const Icon(AppIcons.phrasebook), label: strings.tabPhrasebook),
                  NavigationDestination(icon: const Icon(AppIcons.signToMe), label: strings.tabSignToMe),
                  NavigationDestination(icon: const Icon(AppIcons.settings), label: strings.tabSettings),
                ],
              ),
      ),
    );
  }
}

/// The signer with its frame and, outside the visitor view, the caption bar under it.
class StageArea extends StatelessWidget {
  const StageArea({super.key, required this.visitor, required this.onVisitor});

  final bool visitor;
  final VoidCallback onVisitor;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final palette = DfxPalette.of(context);
    return Padding(
      padding: visitor ? EdgeInsets.zero : const EdgeInsets.fromLTRB(DfxSpace.m, DfxSpace.s, DfxSpace.m, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: visitor ? palette.page : palette.shell,
                borderRadius: BorderRadius.circular(visitor ? 0 : DfxRadius.outer),
                border: Border.all(color: visitor ? palette.page : palette.hairline),
              ),
              child: Padding(
                padding: EdgeInsets.all(visitor ? 0 : DfxRadius.bezel),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(visitor ? 0 : DfxRadius.inner),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      PlayerView(controller: services.player),
                      const _CaptionsOnlyLayer(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!visitor) _CaptionBar(onVisitor: onVisitor),
        ],
      ),
    );
  }
}

/// Text that stands in for signing when the device cannot show the avatar or a phrase cannot be
/// signed (review decision E1: captions only, with the reason).
class _CaptionsOnlyLayer extends StatelessWidget {
  const _CaptionsOnlyLayer();

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final player = services.player;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[player, services.counter]),
      builder: (context, _) {
        final result = services.counter.result;
        final playback = player.playback;
        final unplayable = playback.unplayable;
        final deviceOnly = player.captionsOnly && player.isReady;
        if (!deviceOnly && unplayable == null) return const SizedBox.shrink();
        if (player.surface == PlayerSurface.camera) return const SizedBox.shrink();
        final strings = AppStrings.of(context);
        final palette = DfxPalette.of(context);
        final theme = Theme.of(context);
        final text = result is PhraseResult && result.requestId == playback.requestId
            ? result.phrase.text.of(result.language)
            : (result is PrototypeResult ? result.text : '');
        final String message;
        if (deviceOnly || unplayable == null) {
          message = strings.captionsOnlyDevice;
        } else {
          message = strings.unplayable(unplayable.code, unplayable.coverage);
        }
        return ColoredBox(
          color: palette.page,
          child: Padding(
            padding: const EdgeInsets.all(DfxSpace.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Icon(AppIcons.captions, size: 28),
                const SizedBox(height: DfxSpace.m),
                if (text.isNotEmpty)
                  Text(text, style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
                const SizedBox(height: DfxSpace.m),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Current sign caption, progress, and replay / stop / visitor controls.
class _CaptionBar extends StatelessWidget {
  const _CaptionBar({required this.onVisitor});

  final VoidCallback onVisitor;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final player = services.player;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[player, services.counter, services.settings]),
      builder: (context, _) {
        final strings = AppStrings.of(context);
        final theme = Theme.of(context);
        final palette = DfxPalette.of(context);
        final playback = player.playback;
        final caption = currentCaption(services.counter.result, playback, services.settings.language);
        final showProgress = playback.playing && playback.total > 1 && playback.index >= 0;
        final prototype = services.counter.result is PrototypeResult;
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (caption.isNotEmpty)
                        Text(caption, style: theme.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (showProgress)
                        Text(strings.signProgress(playback.index + 1, playback.total), style: theme.textTheme.bodySmall!.copyWith(color: palette.muted))
                      else if (prototype && caption.isNotEmpty)
                        Text(strings.prototypeBadge, style: theme.textTheme.bodySmall!.copyWith(color: palette.accentText), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.replay,
                onPressed: player.isReady && playback.requestId != null && playback.unplayable == null ? player.replay : null,
                icon: const Icon(AppIcons.replay),
              ),
              IconButton(
                tooltip: strings.stop,
                onPressed: player.isReady && playback.playing ? player.stop : null,
                icon: const Icon(AppIcons.stop),
              ),
              IconButton(
                tooltip: strings.showToVisitor,
                onPressed: onVisitor,
                icon: const Icon(AppIcons.visitor),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Caption for the sign being played: the release phrase's own caption in the app language, the
/// prototype word's label, or nothing.
String currentCaption(CounterResult result, PlaybackState playback, AppLanguage language) {
  if (!playback.playing || playback.index < 0) return '';
  if (result is PhraseResult && result.requestId == playback.requestId) {
    return result.phrase.captionAt(playback.index, language == AppLanguage.ar ? MatchLanguage.ar : MatchLanguage.en);
  }
  return playback.label ?? playback.gloss ?? '';
}

/// Large captions for the visitor view (40/48), with the staff hint to close it.
class VisitorCaptions extends StatelessWidget {
  const VisitorCaptions({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[services.player, services.counter, services.settings]),
      builder: (context, _) {
        final strings = AppStrings.of(context);
        final theme = Theme.of(context);
        final palette = DfxPalette.of(context);
        final result = services.counter.result;
        final playback = services.player.playback;
        final caption = currentCaption(result, playback, services.settings.language);
        final phraseText = switch (result) {
          PhraseResult(:final phrase) => phrase.text.of(services.settings.language == AppLanguage.ar ? MatchLanguage.ar : MatchLanguage.en),
          PrototypeResult(:final text) => text,
          _ => '',
        };
        return ColoredBox(
          color: palette.page,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(DfxSpace.xl, DfxSpace.m, DfxSpace.xl, DfxSpace.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Center(
                      child: Text(
                        caption.isNotEmpty ? caption : phraseText,
                        style: theme.textTheme.displayMedium,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                if (result is PrototypeResult) ...<Widget>[
                  Center(child: PrototypeBadge(label: strings.prototypeBadge)),
                  const SizedBox(height: DfxSpace.s),
                ],
                Text(
                  strings.visitorExitHint,
                  style: theme.textTheme.bodySmall!.copyWith(color: palette.muted),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
