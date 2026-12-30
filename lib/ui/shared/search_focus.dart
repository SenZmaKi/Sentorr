import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Counts requests to type a search, e.g. a shortcut, or Search pressed
/// again while it is already shown.
final searchFocusProvider = NotifierProvider<SearchFocus, int>(SearchFocus.new);

class SearchFocus extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state++;
}
