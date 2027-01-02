import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../sync/devices.dart';
import '../../../../shared/errors/error_reports.dart';
import '../../../../sync/local_networks.dart';
import '../../../../sync/models.dart';
import '../../../../sync/naming.dart';
import '../../../../sync/pairing.dart';
import '../../../../sync/server.dart';
import '../../../../sync/service.dart';
import '../../../components/adaptive_sheet.dart';
import '../../../components/buttons.dart';
import '../../../components/dialog_actions.dart';
import '../../../components/inputs.dart';
import '../../../components/remote/remote.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../../../components/device_icon.dart';
import 'name_tv.dart';

/// Pairs this device with another: wait for one, or join one, then both
/// viewers confirm the same six digits. With [join] it goes straight to that
/// device; [asked] is for one that started pairing with this device.
Future<void> showPairingSheet(
  BuildContext context,
  WidgetRef ref, {
  NearbyDevice? join,
  bool asked = false,
}) async {
  final pairing = ref.read(pairingProvider.notifier)..attended = true;
  await showAdaptiveSheet<void>(
    context,
    maxWidth: 480,
    builder: (_) => _PairingSheet(join: join, asked: asked),
  );
  pairing.attended = false;
  // Closing the sheet cancels a pairing still in progress.
  if (ref.read(pairingProvider) is! PairingIdle) pairing.close();
}

class _PairingSheet extends ConsumerStatefulWidget {
  const _PairingSheet({this.join, this.asked = false});

  final NearbyDevice? join;
  final bool asked;

  @override
  ConsumerState<_PairingSheet> createState() => _PairingSheetState();
}

class _PairingSheetState extends ConsumerState<_PairingSheet> {
  /// What the sheet showed last. Closing it resets pairing, which must not
  /// flash the first step while the sheet slides away.
  Widget? _shown;

  @override
  void initState() {
    super.initState();
    // Showing the sheet makes this device findable, so neither person has to
    // pick who waits and who joins.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reopen());
  }

  void _reopen() {
    if (!mounted || ModalRoute.of(context)?.isActive != true) return;
    if (ref.read(pairingProvider) is! PairingIdle) return;
    final pairing = ref.read(pairingProvider.notifier);
    if (widget.asked) {
      Navigator.pop(context);
    } else if (widget.join case final device?) {
      unawaited(pairing.join(device.address, name: device.name));
    } else {
      pairing.open();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Back to idle (e.g. the window ran out, or "Try again") while still
    // showing: become findable again.
    ref.listen(pairingProvider, (_, next) {
      if (next is PairingIdle) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _reopen());
      }
    });
    final closing = ModalRoute.of(context)?.isActive == false;
    final state = ref.watch(pairingProvider);
    // One that asked and gave up leaves nothing to choose from.
    final over = widget.asked && state is PairingIdle;
    if ((closing || over) && _shown != null) return _shown!;
    return _shown = _content(context, switch (widget.join) {
      final device? when state is PairingIdle => PairingConnecting(device.name),
      _ => state,
    });
  }

  Widget _content(BuildContext context, PairingState state) {
    final pairing = ref.read(pairingProvider.notifier);
    void done() => Navigator.pop(context);
    return FocusScroll(
      child: Column(
        // Each step anew: focus must not pass to the next step's buttons as
        // they take the place of the last.
        key: ValueKey(
          state is PairingIdle || state is PairingOpen
              ? 'choose'
              : state.runtimeType,
        ),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: switch (state) {
          PairingIdle() || PairingOpen() => _choose(context),
          PairingConnecting(:final name) => [
            _heading(context, 'Connecting to $name'),
            const _Spinner(),
            _actions([
              InitialFocus(
                child: SButton.ghost(label: 'Cancel', onPressed: done),
              ),
            ]),
          ],
          PairingCompare(:final code, :final peerName, :final waiting) => [
            _heading(context, 'Does $peerName show this code?'),
            _text(
              context,
              'Pair only if both devices show the same six digits. All your '
              'paired devices will trust it too.',
            ),
            const SizedBox(height: Space.s24),
            Text(
              '${code.substring(0, 3)} ${code.substring(3)}',
              textAlign: TextAlign.center,
              semanticsLabel: code.split('').join(' '),
              // The code is a technical value, so it takes the mono family.
              style: context.type.headline.copyWith(
                color: context.colors.foreground,
                fontFamily: context.type.technical.fontFamily,
              ),
            ),
            if (waiting) ...[
              const SizedBox(height: Space.s16),
              _text(context, 'Waiting for $peerName…', center: true),
            ],
            _actions([
              // Not Match: pairing takes looking at the code first.
              InitialFocus(
                child: SButton.ghost(
                  label: "Doesn't match",
                  onPressed: waiting ? null : () => pairing.decide(false),
                ),
              ),
              SButton.primary(
                label: 'Match',
                loading: waiting,
                onPressed: waiting ? null : () => pairing.decide(true),
              ),
            ]),
          ],
          PairingDone(:final peerName, :final device) => [
            _heading(context, 'Paired with $peerName'),
            _text(
              context,
              'Watch history and lists now sync between all your devices, '
              'and each can stream the others’ downloads on this network.',
            ),
            if (device != null && isUnnamedTv(device.name)) ...[
              const SizedBox(height: Space.s16),
              NameTv(device, onDone: done),
              _actions([SButton.ghost(label: 'Not now', onPressed: done)]),
            ] else
              _actions([
                InitialFocus(
                  child: SButton.primary(label: 'Done', onPressed: done),
                ),
              ]),
          ],
          PairingFailed(:final message) => [
            _heading(context, "Couldn't pair"),
            _text(context, message),
            _actions([
              if (widget.asked)
                InitialFocus(
                  child: SButton.ghost(label: 'Close', onPressed: done),
                )
              else ...[
                SButton.ghost(label: 'Close', onPressed: done),
                InitialFocus(
                  child: SButton.primary(
                    label: 'Try again',
                    onPressed: pairing.close,
                  ),
                ),
              ],
            ]),
          ],
        },
      ),
    );
  }

  List<Widget> _choose(BuildContext context) {
    // Every device found, those waiting first: the announcement that one is
    // waiting can lag behind, and the host refuses if it is not.
    final devices = ref.watch(devicesProvider);
    final nearby = [
      for (final d in ref.watch(nearbyDevicesProvider).values)
        if (devices.byId(d.id) == null) d,
    ]..sort((a, b) => (b.pairing ? 1 : 0) - (a.pairing ? 1 : 0));
    final name = devices.identity.name;
    return [
      _heading(context, 'Pair a device'),
      _text(
        context,
        'Open Sentorr on your other device too, then '
        '${context.input == InputMode.remote ? 'choose' : 'tap'} it below. '
        'Both must be on the same network. This device shows up there as '
        '$name.',
      ),
      const SizedBox(height: Space.s16),
      if (nearby.isEmpty)
        Row(
          spacing: Space.s12,
          children: [
            SizedBox.square(
              dimension: IconSizes.control,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: context.colors.action,
              ),
            ),
            Expanded(child: _text(context, 'Looking for devices…')),
          ],
        )
      else
        InitialFocus(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final d in nearby)
                Padding(
                  // Devices come, go and change places while one is chosen.
                  key: ValueKey(d.id),
                  padding: const EdgeInsets.only(bottom: Space.s8),
                  child: SButton(
                    label: d.name,
                    icon: deviceIcon(d.kind),
                    onPressed: () => ref
                        .read(pairingProvider.notifier)
                        .join(d.address, name: d.name),
                  ),
                ),
            ],
          ),
        ),
      const SizedBox(height: Space.s16),
      const _AddressForm(),
      const _Addresses(),
      _actions([
        SButton.ghost(label: 'Cancel', onPressed: () => Navigator.pop(context)),
      ]),
    ];
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: Space.s8),
    child: Text(
      text,
      style: context.type.title.copyWith(color: context.colors.foreground),
    ),
  );

  Widget _text(BuildContext context, String text, {bool center = false}) =>
      Text(
        text,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: context.type.body.copyWith(
          color: context.colors.foregroundSecondary,
        ),
      );

  Widget _actions(List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: Space.s24),
    child: DialogActions(children: children),
  );
}

/// Joins a device by the address it shows, for networks that hide devices
/// from each other's discovery.
class _AddressForm extends ConsumerStatefulWidget {
  const _AddressForm();

  @override
  ConsumerState<_AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends ConsumerState<_AddressForm> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _join() {
    final address = parseDeviceAddress(_controller.text);
    if (address == null) {
      setState(() => _error = 'Enter an address like 192.168.1.20:47615');
      ErrorReports.report('Invalid device address', _error!);
      return;
    }
    setState(() => _error = null);
    ref.read(pairingProvider.notifier).join(address);
  }

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Space.s8,
    children: [
      Expanded(
        child: InitialFocus(
          child: STextField(
            controller: _controller,
            hint: 'Or enter its address',
            semanticLabel: 'Address of the device to pair with',
            technical: true,
            errorText: _error,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _join(),
          ),
        ),
      ),
      SButton(label: 'Join', onPressed: _join),
    ],
  );
}

/// `host`, `host:port` or `[v6]:port`; the default port when none is given.
DeviceAddress? parseDeviceAddress(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse('https://$trimmed');
  if (uri == null ||
      uri.host.isEmpty ||
      RegExp(r'\s').hasMatch(trimmed) ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  try {
    final port = uri.hasPort ? uri.port : preferredSyncPort;
    if (port < 1 || port > 65535) return null;
    return (host: uri.host, port: port);
  } on FormatException {
    return null;
  }
}

/// This device's addresses, for the other to enter by hand.
class _Addresses extends ConsumerWidget {
  const _Addresses();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final port = ref.watch(syncServiceProvider).server.port;
    return FutureBuilder(
      future: NetworkInterface.list(type: InternetAddressType.IPv4),
      builder: (context, snapshot) {
        final addresses = [
          for (final i in localNetworks(snapshot.data ?? const []))
            for (final a in i.addresses)
              if (!a.isLoopback && !a.isLinkLocal) '${a.address}:$port',
        ];
        if (addresses.isEmpty || port == 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: Space.s16),
          child: Text(
            'Not listed? On the other device, enter ${addresses.join(' or ')}',
            style: context.type.bodySmall.copyWith(
              color: context.colors.foregroundSecondary,
            ),
          ),
        );
      },
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.s24),
    child: Center(
      child: SizedBox.square(
        dimension: IconSizes.control,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: context.colors.action,
        ),
      ),
    ),
  );
}
