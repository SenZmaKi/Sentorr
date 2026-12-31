import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../../settings/streaming_settings.dart';
import '../../../components/buttons.dart';
import '../../../shared/theme/theme.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import '../settings_search.dart';

/// Formats that decode or display their own way instead of the default,
/// folded away until asked for or searched.
class VideoFormatsTile extends ConsumerStatefulWidget
    implements SettingsSearchable {
  const VideoFormatsTile({super.key});

  @override
  bool matches(SettingsSearch? search) =>
      search == null ||
      search.matches([
        'Per format',
        'video codec decoder renderer h264 h265 x264 x265 avc '
            '${VideoFormat.values.map((format) => format.label).join(' ')}',
      ]);

  @override
  ConsumerState<VideoFormatsTile> createState() => _VideoFormatsTileState();
}

class _VideoFormatsTileState extends ConsumerState<VideoFormatsTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final formats = ref.watch(
      settingsProvider.select((s) => s.streaming.videoFormats),
    );
    final searching = SettingsQuery.of(context)?.search != null;
    final open = _open || searching;
    final count = formats.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          icon: Icons.tune_rounded,
          title: 'Per format',
          subtitle: switch (count) {
            0 => 'Every video format uses the settings above',
            1 => '1 format has its own settings',
            _ => '$count formats have their own settings',
          },
          trailing: searching
              ? null
              : SButton(
                  label: open ? 'Hide' : 'Customize',
                  onPressed: () => setState(() => _open = !open),
                ),
        ),
        if (open)
          for (final format in VideoFormat.values) ...[
            Divider(
              height: 1,
              thickness: 1,
              color: context.colors.borderSubtle,
            ),
            _FormatRow(format: format, config: formats[format]?.normalized()),
          ],
      ],
    );
  }
}

class _FormatRow extends ConsumerWidget {
  const _FormatRow({required this.format, required this.config});

  final VideoFormat format;

  /// Null follows the default.
  final VideoCompatibility? config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void save(VideoCompatibility? next) => ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            streaming: s.streaming.copyWith(
              videoFormats: s.streaming.videoFormats.set(format, next),
            ),
          ),
        );
    final config = this.config;
    final renderers = VideoCompatibility.renderers();
    return SettingsTile(
      title: format.label,
      trailing: Wrap(
        spacing: Space.s8,
        runSpacing: Space.s8,
        children: [
          ChoiceField<VideoDecoderMode?>(
            value: config?.decoder,
            options: [null, ...VideoCompatibility.decoders()],
            labelOf: (mode) => mode?.label ?? 'Use default',
            semanticLabel: '${format.label} decoder',
            onChanged: (mode) => save(
              mode == null
                  ? null
                  : (config ?? const VideoCompatibility()).copyWith(
                      decoder: mode,
                    ),
            ),
          ),
          if (config != null && renderers.length > 1)
            ChoiceField<VideoRendererMode>(
              value: config.renderer,
              options: renderers,
              labelOf: (mode) => mode.label,
              semanticLabel: '${format.label} renderer',
              onChanged: (mode) => save(config.copyWith(renderer: mode)),
            ),
        ],
      ),
    );
  }
}
