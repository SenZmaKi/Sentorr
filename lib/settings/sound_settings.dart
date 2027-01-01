import 'json.dart';

/// How many channels the sound leaves the player with.
enum SoundChannels {
  /// As many as the system's output takes.
  auto('Auto'),

  /// Surround mixed down to two.
  stereo('Stereo'),

  /// Dolby and DTS sent on as they are, for a receiver to decode.
  passthrough('Surround to receiver');

  const SoundChannels(this.label);
  final String label;
}

/// An audio output of this machine. [name] is mpv's own, and [label] what the
/// system calls it, kept to name one that is not connected.
class SoundDevice {
  const SoundDevice(this.name, this.label);
  final String name, label;

  static SoundDevice? fromJson(Object? json) => switch (json) {
    {'name': final String name, 'label': final String label}
        when name.isNotEmpty =>
      SoundDevice(name, label),
    _ => null,
  };

  Map<String, dynamic> toJson() => {'name': name, 'label': label};

  @override
  bool operator ==(Object other) => other is SoundDevice && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

/// How the player sounds on this device. All of it follows from the speakers
/// and the room, Night mode included, so none goes along when playback moves.
class SoundSettings {
  const SoundSettings({
    this.nightMode = false,
    this.channels = SoundChannels.auto,
    this.device,
  });

  final bool nightMode;
  final SoundChannels channels;

  /// Null follows the system's default output.
  final SoundDevice? device;

  SoundSettings copyWith({bool? nightMode, SoundChannels? channels}) =>
      SoundSettings(
        nightMode: nightMode ?? this.nightMode,
        channels: channels ?? this.channels,
        device: device,
      );

  SoundSettings withDevice(SoundDevice? device) =>
      SoundSettings(nightMode: nightMode, channels: channels, device: device);

  factory SoundSettings.fromJson(Object? value) {
    final json = jsonObject(value);
    return SoundSettings(
      nightMode: jsonBool(json['nightMode'], false),
      channels: jsonEnum(
        SoundChannels.values,
        json['channels'],
        SoundChannels.auto,
      ),
      device: SoundDevice.fromJson(json['device']),
    );
  }

  Map<String, dynamic> toJson() => {
    'nightMode': nightMode,
    'channels': channels.name,
    'device': device?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is SoundSettings &&
      other.nightMode == nightMode &&
      other.channels == channels &&
      other.device == device;
  @override
  int get hashCode => Object.hash(nightMode, channels, device);
}
