/// What a device is, for its icon.
enum DeviceKind {
  phone,
  tablet,
  tv,
  computer;

  /// Null for none, or one this build does not know.
  static DeviceKind? parse(Object? name) =>
      values.where((kind) => kind.name == name).firstOrNull;
}
