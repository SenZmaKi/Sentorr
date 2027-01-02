import '../live/topic.dart';

/// A text field waiting for text on a device that is hard to type on, for
/// one with a keyboard to fill in.
class SharedField {
  const SharedField({
    required this.id,
    required this.label,
    required this.text,
    this.obscured = false,
    this.keyboard = 0,
    this.searches = false,
  });

  /// Another each time a field gets focus.
  final String id;

  /// What it is for, e.g. "Search movies, series and people".
  final String label;

  /// What it holds. Empty when [obscured], whatever it holds.
  final String text;

  /// A password: its text never leaves the device.
  final bool obscured;

  /// A Flutter `TextInputType.index`.
  final int keyboard;

  /// Submitting it searches, rather than just being done.
  final bool searches;
}

/// The field with focus. None for most of the time.
final sharedFieldTopic = LiveTopic<SharedField>(
  'field',
  encode: (field) => {
    'id': field.id,
    'label': field.label,
    'text': field.obscured ? '' : field.text,
    'obscured': field.obscured,
    'keyboard': field.keyboard,
    'searches': field.searches,
  },
  decode: (json) => switch (json) {
    {'id': final String id, 'label': final String label} => SharedField(
      id: id,
      label: label,
      text: json['text'] as String? ?? '',
      obscured: json['obscured'] == true,
      keyboard: json['keyboard'] as int? ?? 0,
      searches: json['searches'] == true,
    ),
    _ => null,
  },
);

/// What another device can do to a [SharedField]. Each names it by `id` and
/// carries all of its `text`, so a lost or repeated one does no harm.
abstract final class FieldCommand {
  static const type = 'field.type';

  /// Types, then submits as its own keyboard would.
  static const submit = 'field.submit';
}
