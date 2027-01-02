import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/remote/focus_item.dart';
import 'package:sentorr/ui/components/remote/focus_targets.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

/// What a 1080p television lays out at.
const tvSize = Size(960, 540);

/// Buttons of a TV remote, for [press].
abstract final class Remote {
  static const up = LogicalKeyboardKey.arrowUp;
  static const down = LogicalKeyboardKey.arrowDown;
  static const left = LogicalKeyboardKey.arrowLeft;
  static const right = LogicalKeyboardKey.arrowRight;
  static const select = LogicalKeyboardKey.select;
  static const directions = [up, down, left, right];
}

/// Pumps [child] as the home of the app on a television: 960×540, remote
/// input and the theme and focus the app itself sets up. A bare page is
/// wrapped as the shell would ([PageFocus]); pass `page: false` for the
/// whole `AppShell`, which does it for its pages.
///
/// Pass either [overrides], or a [container] the test keeps. [size] and
/// [input] stand in another device that shares what is under test.
Future<void> pumpTv(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
  ProviderContainer? container,
  Brightness brightness = Brightness.dark,
  bool reduceMotion = false,
  bool page = true,
  Size size = tvSize,
  InputMode input = InputMode.remote,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = MaterialApp(
    theme: buildSentorrTheme(brightness, input: input),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: AdaptiveScope(
        input: input,
        child: RemoteHost(child: child!),
      ),
    ),
    home: page ? Scaffold(body: PageFocus(child: child)) : child,
  );
  await tester.pumpWidget(
    container == null
        ? ProviderScope(overrides: overrides, child: app)
        : UncontrolledProviderScope(container: container, child: app),
  );
  await settleTv(tester);
}

/// Loads the app's own text faces, for a test of what fits. Without it text
/// is set in squares, far wider than the real thing.
Future<void> loadTvFonts() async {
  for (final family in ['Barlow', 'Inter']) {
    final font = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'SemiBold']) {
      font.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await font.load();
  }
}

/// Lets focus, scrolling and entrances finish. Unlike `pumpAndSettle` it
/// copes with spinners and other animation that never ends.
Future<void> settleTv(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    // Two frames at least: focus moves in the one after the press.
    if (i > 0 && !tester.binding.hasScheduledFrame) return;
  }
}

/// Presses [key] on the remote, [times] over, settling after each. [hold]
/// instead repeats it as fast as a held key, settling once at the end.
Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  int times = 1,
  bool hold = false,
}) async {
  if (hold) {
    await tester.sendKeyDownEvent(key);
    for (var i = 1; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.sendKeyRepeatEvent(key);
    }
    await tester.sendKeyUpEvent(key);
    return settleTv(tester);
  }
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await settleTv(tester);
  }
}

/// The accessible name or text of the focused control; null when nothing is
/// focused.
String? focusedLabel() {
  final node = FocusManager.instance.primaryFocus;
  return node == null || node is FocusScopeNode ? null : _name(node);
}

/// Fails unless some control has focus and is fully inside the window and
/// every list around it (or fills them, when it is larger).
void expectFocusVisible() {
  final node = FocusManager.instance.primaryFocus;
  expect(node, isNotNull, reason: 'nothing is focused');
  expect(node, isNot(isA<FocusScopeNode>()), reason: 'focus was lost');
  _expectVisible(node!, 'on arrival');
}

/// Walks every way a remote can go from the focused control (or the first,
/// with none) and fails when:
///
/// - focus is lost, or lands somewhere out of view;
/// - an enabled control in the route cannot be reached, unless [ignoring]
///   accepts its name;
/// - somewhere reachable has no way back to the start.
///
/// It presses only directions, never Select, and tries every way from every
/// control but those [skipping] (which lead to other content, say), so give
/// fakes short lists; past [limit] controls it gives up.
Future<void> expectRemoteReachesAll(
  WidgetTester tester, {
  bool Function(String name)? ignoring,
  bool Function(String name, LogicalKeyboardKey direction)? skipping,
  int limit = 150,
}) async {
  if (focusedLabel() == null) await press(tester, Remote.down);
  expectFocusVisible();
  final start = FocusManager.instance.primaryFocus!;
  final route = routeScopeOf(start)!;
  final startKey = _key(start);
  final names = {startKey: _name(start)};
  final waysIn = <Object, Set<Object>>{};
  // Those a lazy list unbuilt before every way from them was tried.
  final lost = <Object>{};
  // The latest found goes first, while its list still has it built.
  final found = [(start, startKey)];
  while (found.isNotEmpty) {
    if (names.length > limit) {
      fail('more than $limit controls; give fakes less, or raise the limit');
    }
    final (from, fromKey) = found.removeLast();
    for (final direction in Remote.directions) {
      if (skipping?.call(names[fromKey]!, direction) ?? false) continue;
      if (!isFocusTarget(from)) {
        lost.add(fromKey);
        break;
      }
      from.requestFocus();
      await settleTv(tester);
      await press(tester, direction);
      final to = FocusManager.instance.primaryFocus;
      final way = '${direction.keyLabel} from "${names[fromKey]}"';
      if (to == null || to is FocusScopeNode) fail('$way loses focus');
      _expectVisible(to, 'after $way');
      final toKey = _key(to);
      if (toKey == fromKey) continue;
      waysIn.putIfAbsent(toKey, () => {}).add(fromKey);
      if (names.containsKey(toKey)) continue;
      names[toKey] = _name(to);
      found.add((to, toKey));
    }
  }

  final missed = [
    for (final node in route.traversalDescendants)
      if (isFocusTarget(node) && !names.containsKey(_key(node))) _name(node),
  ].where((name) => !(ignoring?.call(name) ?? false));
  expect(missed, isEmpty, reason: 'out of reach of the remote');

  // What leads back to the start, found backwards from it.
  final returns = {startKey};
  final behind = [startKey];
  while (behind.isNotEmpty) {
    for (final from in waysIn[behind.removeLast()] ?? const <Object>{}) {
      if (returns.add(from)) behind.add(from);
    }
  }
  expect(
    [
      for (final MapEntry(:key, :value) in names.entries)
        if (!returns.contains(key) && !lost.contains(key)) value,
    ],
    isEmpty,
    reason: 'the remote is trapped there',
  );
}

/// Tells controls apart across a lazy list rebuilding them.
Object _key(FocusNode node) {
  final item = FocusItemState.maybeOf(node.context!);
  final group = item?.group;
  return group == null ? node : (group, item!.widget.index, _name(node));
}

String _name(FocusNode node) {
  final context = node.context!;
  final label = context
      .findAncestorWidgetOfExactType<Interactive>()
      ?.semanticLabel;
  if (label != null && Interactive.owns(node)) return label;
  String? text;
  void visit(Element element) {
    if (text != null) return;
    switch (element.widget) {
      case Semantics(properties: SemanticsProperties(:final label?)):
        text = label;
      case Text(:final data?):
        text = data;
      default:
        element.visitChildren(visit);
    }
  }

  visit(context as Element);
  // A text field is named by what is around it.
  if (text == null) {
    context.visitAncestorElements((element) {
      if (element.widget case Semantics(
        properties: SemanticsProperties(:final label?),
      )) {
        text = label;
      }
      return text == null;
    });
  }
  return text ?? node.debugLabel ?? '$node';
}

void _expectVisible(FocusNode node, String when) {
  final context = node.context! as Element;
  var view = Offset.zero & tvSize;
  context.visitAncestorElements((element) {
    if (element case StatefulElement(state: ScrollableState _)) {
      view = view.intersect(layoutRect(element));
    }
    return true;
  });
  final rect = focusRect(node);
  final shown = rect.intersect(view);
  final whole =
      (shown.width >= rect.width - 1 || shown.width >= view.width - 1) &&
      (shown.height >= rect.height - 1 || shown.height >= view.height - 1);
  if (rect.isEmpty || !whole) {
    fail('"${_name(node)}" at $rect is outside $view $when');
  }
}
