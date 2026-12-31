import '../player_ui.dart';

/// Moves between settings pages, and says where a TV remote starts on one.
class SettingsNav {
  const SettingsNav(this.ui, this.page, this.left);

  final PlayerUi ui;
  final PlayerSettingsPage page;

  /// The page shown before this one; null when settings just opened.
  final PlayerSettingsPage? left;

  void go(PlayerSettingsPage page) => ui.openSettings(page);
  void back() => ui.openSettings(page.parent ?? PlayerSettingsPage.root);

  /// Back from a page beneath this one, rather than arriving at it.
  bool get returned => left?.parent == page;

  /// Whether the row leading to [to] is where a remote starts: the one it
  /// came back from, or on arriving the page's [first] row.
  bool starts(PlayerSettingsPage to, {bool first = false}) =>
      returned ? left == to : first;
}
