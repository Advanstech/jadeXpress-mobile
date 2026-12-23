import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the physical keyboard drive the PIN pad.
///
/// A cashier on a POS terminal, a manager reviewing on a laptop, or anyone on
/// the Chrome harness expects to type the PIN instead of tapping it. This
/// listens globally (not through focus) because the pad's buttons steal focus
/// the moment they are tapped — but it stands down immediately when a real
/// text field has focus, so the password stage, the recovery sheet and any
/// search box keep their own keys.
class PinKeyboardScope extends StatefulWidget {
  const PinKeyboardScope({
    super.key,
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
    this.onBack,
    required this.child,
  });

  /// False while a request is in flight, a sheet is open, or the stage that is
  /// on screen is not the PIN stage.
  final bool enabled;
  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;
  final VoidCallback? onBack;
  final Widget child;

  @override
  State<PinKeyboardScope> createState() => _PinKeyboardScopeState();
}

class _PinKeyboardScopeState extends State<PinKeyboardScope> {
  static final _numpad = <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.numpad0: 0,
    LogicalKeyboardKey.numpad1: 1,
    LogicalKeyboardKey.numpad2: 2,
    LogicalKeyboardKey.numpad3: 3,
    LogicalKeyboardKey.numpad4: 4,
    LogicalKeyboardKey.numpad5: 5,
    LogicalKeyboardKey.numpad6: 6,
    LogicalKeyboardKey.numpad7: 7,
    LogicalKeyboardKey.numpad8: 8,
    LogicalKeyboardKey.numpad9: 9,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!widget.enabled) return false;
    // A focused text field owns its keys — never eat them.
    if (_isTypingInAField) return false;

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) widget.onSubmit();
      return true;
    }
    if (key == LogicalKeyboardKey.backspace) {
      // Holding backspace repeats, exactly like the pad's own key.
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        widget.onBackspace();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) {
        widget.onBack?.call();
      }
      return true;
    }

    final digit = _digitOf(event, key);
    if (digit == null) return false;
    if (event is KeyDownEvent) widget.onDigit(digit);
    return true;
  }

  /// Resolves a key to 0-9 across platforms: the character is reliable on web
  /// and mobile, the key label covers desktop boards, and the numpad map covers
  /// layouts that report neither.
  int? _digitOf(KeyEvent event, LogicalKeyboardKey key) {
    final pad = _numpad[key];
    if (pad != null) return pad;

    final char = event.character;
    final fromChar = _asDigit(char);
    if (fromChar != null) return fromChar;

    return _asDigit(key.keyLabel);
  }

  int? _asDigit(String? value) {
    if (value == null || value.length != 1) return null;
    final code = value.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39 ? code - 0x30 : null;
  }

  /// True when the focused thing is a text field.
  ///
  /// A TextField's focus node sits in a `Focus` that is *outside* the
  /// EditableText (its descendants hold no editable), so this watches for the
  /// field's tap region and undo scope instead — both only appear inside a
  /// real text field, and neither appears anywhere in the PIN pad.
  bool get _isTypingInAField {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;

    var typing = false;
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is EditableText ||
          widget is TextFieldTapRegion ||
          widget is UndoHistory) {
        typing = true;
        return false;
      }
      return true;
    });
    return typing;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
