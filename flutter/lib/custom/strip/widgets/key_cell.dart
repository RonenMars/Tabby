import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';
import '../models/key_def.dart';
import '../models/modifier_state.dart';

const kKeyBaseWidth = 44.0;
const _kHeight = 40.0;
const _kRepeatDelay = Duration(milliseconds: 400);
const _kRepeatInterval = Duration(milliseconds: 60);

typedef AsyncCallback = Future<void> Function();

class KeyCell extends StatelessWidget {
  final KeyDef keyDef;
  final ModifierController modifierController;
  final VoidCallback onTap;
  // When set, the first tap waits kDoubleTapTimeout. A second tap in that
  // window calls onDoubleTap and does not call onTap.
  final VoidCallback? onDoubleTap;

  // Used for KeyType.regular — split press lifecycle so the held modifier
  // can stay down until the in-flight tap finishes (avoids a race where the
  // modifier release outpaces the regular key's keyUp on the wire).
  final AsyncCallback? onPressStart;
  final VoidCallback? onPressEnd;

  // Drawn instead of keyDef.label on a plain tap key.
  final Widget? child;

  const KeyCell({
    super.key,
    required this.keyDef,
    required this.modifierController,
    required this.onTap,
    this.onDoubleTap,
    this.onPressStart,
    this.onPressEnd,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (keyDef.type == KeyType.modifier) {
      return ListenableBuilder(
        listenable: modifierController,
        builder: (ctx, _) {
          final mode = modifierController.modeFor(keyDef.keyName);
          return _KeyButton(
            label: keyDef.label,
            widthFactor: keyDef.widthFactor,
            height: keyDef.height,
            mode: mode,
            onTap: onTap,
            onLongPressStart: (_) => modifierController.hold(keyDef.keyName),
            onLongPressEnd: (_) => modifierController.release(keyDef.keyName),
          );
        },
      );
    }

    if (keyDef.type == KeyType.regular && onPressStart != null) {
      return _RepeatingKeyButton(
        label: keyDef.label,
        widthFactor: keyDef.widthFactor,
        height: keyDef.height,
        onPressStart: onPressStart!,
        onPressEnd: onPressEnd,
      );
    }

    return _KeyButton(
      label: keyDef.label,
      widthFactor: keyDef.widthFactor,
      height: keyDef.height,
      mode: ModifierMode.off,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: child,
    );
  }
}

// A screen with the number of the remote display being shown.
class DisplayNumberIcon extends StatelessWidget {
  // Null when no single display is shown.
  final int? number;
  final String semanticLabel;

  const DisplayNumberIcon({
    super.key,
    required this.number,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Icon(Icons.monitor,
            size: 28,
            color: AppTokens.colorTextHigh,
            semanticLabel: semanticLabel),
        if (number != null)
          // Lifted to sit in the screen, above the stand.
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '$number',
              style: AppTokens.fontKey.copyWith(
                  color: AppTokens.colorTextHigh, fontSize: 11, height: 1),
            ),
          ),
      ],
    );
  }
}

class _KeyButton extends StatefulWidget {
  final String label;
  final double widthFactor;
  final double? height;
  final ModifierMode mode;
  final VoidCallback onTap;
  final VoidCallback? onDoubleTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressEndCallback? onLongPressEnd;
  final Widget? child;

  const _KeyButton({
    required this.label,
    required this.widthFactor,
    required this.mode,
    required this.onTap,
    this.onDoubleTap,
    this.height,
    this.onLongPressStart,
    this.onLongPressEnd,
    this.child,
  });

  @override
  State<_KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<_KeyButton> {
  Timer? _singleTap;

  @override
  void dispose() {
    _singleTap?.cancel();
    super.dispose();
  }

  // GestureDetector.onDoubleTap still lets the second tap win as onTap.
  // On the display key that second tap dismissed the ◀ / ▶ popup and stepped the display.
  void _handleTap() {
    final onDoubleTap = widget.onDoubleTap;
    if (onDoubleTap == null) {
      widget.onTap();
      return;
    }
    if (_singleTap != null) {
      _singleTap!.cancel();
      _singleTap = null;
      onDoubleTap();
      return;
    }
    _singleTap = Timer(kDoubleTapTimeout, () {
      _singleTap = null;
      widget.onTap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    final bg = switch (mode) {
      ModifierMode.off => AppTokens.colorBgSurface,
      ModifierMode.oneShot =>
        AppTokens.colorPrimary.withValues(alpha: 0.45),
      ModifierMode.sticky || ModifierMode.held => AppTokens.colorPrimary,
    };
    final fg = mode == ModifierMode.off ? AppTokens.colorTextHigh : Colors.white;
    return GestureDetector(
      onTap: _handleTap,
      onLongPressStart: widget.onLongPressStart,
      onLongPressEnd: widget.onLongPressEnd,
      child: _KeyVisual(
        label: widget.label,
        widthFactor: widget.widthFactor,
        height: widget.height,
        bg: bg,
        fg: fg,
        child: widget.child,
      ),
    );
  }
}

// Press-down repeats the key after a delay, like a real keyboard.
// onPressStart is called once on touch-down and again every interval; the
// caller awaits it via the stored Future so onPressEnd can wait for the
// in-flight tap to flush before releasing one-shot modifiers.
class _RepeatingKeyButton extends StatefulWidget {
  final String label;
  final double widthFactor;
  final double? height;
  final AsyncCallback onPressStart;
  final VoidCallback? onPressEnd;

  const _RepeatingKeyButton({
    required this.label,
    required this.widthFactor,
    required this.onPressStart,
    this.height,
    this.onPressEnd,
  });

  @override
  State<_RepeatingKeyButton> createState() => _RepeatingKeyButtonState();
}

class _RepeatingKeyButtonState extends State<_RepeatingKeyButton> {
  Timer? _delay;
  Timer? _repeat;
  Future<void>? _pending;

  @override
  void dispose() {
    _stopTimers();
    super.dispose();
  }

  void _start() {
    HapticFeedback.lightImpact();
    _pending = widget.onPressStart();
    _delay = Timer(_kRepeatDelay, () {
      _repeat = Timer.periodic(_kRepeatInterval, (_) {
        _pending = widget.onPressStart();
      });
    });
  }

  void _stopTimers() {
    _delay?.cancel();
    _delay = null;
    _repeat?.cancel();
    _repeat = null;
  }

  Future<void> _release() async {
    _stopTimers();
    final pending = _pending;
    if (pending != null) {
      await pending;
    }
    widget.onPressEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _start(),
      onTapUp: (_) => unawaited(_release()),
      onTapCancel: () => unawaited(_release()),
      child: _KeyVisual(
        label: widget.label,
        widthFactor: widget.widthFactor,
        height: widget.height,
        bg: AppTokens.colorBgSurface,
        fg: AppTokens.colorTextHigh,
      ),
    );
  }
}

class _KeyVisual extends StatelessWidget {
  final String label;
  final double widthFactor;
  final double? height;
  final Color bg;
  final Color fg;
  final Widget? child;

  const _KeyVisual({
    required this.label,
    required this.widthFactor,
    required this.bg,
    required this.fg,
    this.height,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: kKeyBaseWidth * widthFactor,
      height: height ?? _kHeight,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusKey),
      ),
      alignment: Alignment.center,
      child: child ??
          Text(
            label,
            style: AppTokens.fontKey.copyWith(color: fg, fontSize: 14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
    );
  }
}
