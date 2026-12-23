import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// The catalogue's photo spec. The API produces exactly this so a phone photo
/// lands beside `/products/*.png` and reads as one family: a square, the
/// product centred at ~84% of the frame, and no backdrop.
const kProductPhotoSpec = '1024 × 1024 · transparent PNG';

/// What the API proved about the photo it just processed.
class ProductPhotoResult {
  const ProductPhotoResult({
    required this.url,
    required this.transparent,
    required this.confidence,
    this.fragments = 1,
    required this.kb,
  });

  /// Either a Cloudinary URL or an inline `data:image/png;base64,…` URI — the
  /// storefront, the POS and this app all render both.
  final String url;
  final bool transparent;

  /// `low` means the product and its surface were too close in colour for the
  /// cut-out to be trusted.
  final String confidence;

  /// Separate pieces the cut-out left behind. More than one means the photo
  /// showed other things on the surface, not just the product.
  final int fragments;
  final int kb;

  bool get isClean => transparent && confidence == 'high';
}

/// The framing square mapped back onto the original photo, in normalised
/// (0–1) image coordinates.
class FramingCrop {
  const FramingCrop(this.x, this.y, this.width, this.height);

  final double x;
  final double y;
  final double width;
  final double height;

  Map<String, double> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };
}

/// Maps the framing square the manager positioned onto the pixels behind it.
///
/// The photo is shown as a centred cover-fit inside a square of [boxSize]
/// logical pixels, then zoomed by [scale] (1 = exactly covering) and dragged by
/// [offset]. Anything outside the square is cropped away, so the API only ever
/// sees the part of the frame the manager chose.
FramingCrop framingCrop({
  required double boxSize,
  required double imageWidth,
  required double imageHeight,
  required double scale,
  required Offset offset,
}) {
  final cover = math.max(boxSize / imageWidth, boxSize / imageHeight) * scale;
  final x = _window(
    _boxToImage(0, boxSize, offset.dx, cover, imageWidth) / imageWidth,
    _boxToImage(boxSize, boxSize, offset.dx, cover, imageWidth) / imageWidth,
  );
  final y = _window(
    _boxToImage(0, boxSize, offset.dy, cover, imageHeight) / imageHeight,
    _boxToImage(boxSize, boxSize, offset.dy, cover, imageHeight) / imageHeight,
  );
  return FramingCrop(x.$1, y.$1, x.$2, y.$2);
}

/// One axis of the framing square, kept inside the photo and never degenerate:
/// the API rejects a crop that runs off the image or is too small to cut.
(double, double) _window(double from, double to, [double minSpan = 0.05]) {
  var start = from.clamp(0.0, 1.0);
  var end = to.clamp(0.0, 1.0);
  if (end - start < minSpan) {
    if (start + minSpan > 1) start = 1 - minSpan;
    end = start + minSpan;
  }
  return (start, end - start);
}

double _boxToImage(
  double box,
  double boxSize,
  double shift,
  double cover,
  double extent,
) {
  // Box centre is the anchor: the image is centred first, then dragged.
  return (box - boxSize / 2 - shift) / cover + extent / 2;
}

/// One pinch/drag update to the framing transform: zooms about the fingers'
/// focal point, follows the drag, then clamps so the square never shows empty
/// space. Kept pure so the gesture maths can be unit-tested without a phone.
Offset updateFramingOffset({
  required Offset offset,
  required Offset focalFromCenter,
  required double previousScale,
  required double nextScale,
  required Offset panDelta,
  required Size boxSize,
  required Size imageSize,
}) {
  if (boxSize.isEmpty || imageSize.isEmpty || previousScale <= 0) {
    return Offset.zero;
  }
  final ratio = nextScale / previousScale;
  // Screen position of a point on the photo is centre + offset + q * scale.
  // Solving for the offset that keeps the point under the focal fixed gives
  // the expression below; the drag delta is applied on top.
  final anchored = focalFromCenter - (focalFromCenter - offset) * ratio;
  final moved = anchored + panDelta;
  final cover =
      math.max(
        boxSize.width / imageSize.width,
        boxSize.height / imageSize.height,
      ) *
      nextScale;
  final maxX = math.max(0.0, (imageSize.width * cover - boxSize.width) / 2);
  final maxY = math.max(0.0, (imageSize.height * cover - boxSize.height) / 2);
  return Offset(moved.dx.clamp(-maxX, maxX), moved.dy.clamp(-maxY, maxY));
}

/// Rotates a photo a quarter turn. The result is a PNG so the rotated frame is
/// what the canvas, the crop and the upload all see — phone photos shot
/// sideways land upright in the catalogue instead of on their side.
Future<Uint8List> rotateProductPhoto(
  Uint8List source, {
  required bool clockwise,
}) async {
  final codec = await ui.instantiateImageCodec(source);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final width = image.width;
  final height = image.height;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  if (clockwise) {
    // New canvas is height × width; (x, y) lands at (height - y, x).
    canvas.translate(height.toDouble(), 0);
    canvas.rotate(math.pi / 2);
  } else {
    // (x, y) lands at (y, width - x).
    canvas.translate(0, width.toDouble());
    canvas.rotate(-math.pi / 2);
  }
  canvas.drawImage(
    image,
    Offset.zero,
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final rotated = await picture.toImage(height, width);
  final data = await rotated.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  rotated.dispose();
  if (data == null) {
    throw StateError('Could not encode the rotated photo');
  }
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// Ask for, then process, a product photo. Returns null when the manager
/// cancels or leaves the sheet without accepting a result.
Future<ProductPhotoResult?> openProductPhotoStudio(
  BuildContext context,
  SessionController session, {
  String? productName,
}) async {
  // The server refuses product writes to roles below stock officer; hiding
  // the studio up front means a cashier is told why instead of failing after
  // the photo has already been taken.
  if (session.staff?.canManageInventory != true) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Your role cannot change product photos.')),
    );
    return null;
  }
  return showModalBottomSheet<ProductPhotoResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        _ProductPhotoStudio(session: session, productName: productName),
  );
}

enum _Stage { choose, frame, review }

class _ProductPhotoStudio extends StatefulWidget {
  const _ProductPhotoStudio({required this.session, this.productName});

  final SessionController session;
  final String? productName;

  @override
  State<_ProductPhotoStudio> createState() => _ProductPhotoStudioState();
}

class _ProductPhotoStudioState extends State<_ProductPhotoStudio> {
  final ImagePicker _picker = ImagePicker();

  _Stage _stage = _Stage.choose;
  Uint8List? _bytes;
  String? _dataUrl;
  Size _imageSize = Size.zero;
  double _boxSize = 0;

  double _scale = 1;
  Offset _offset = Offset.zero;
  double _scaleAtGestureStart = 1;

  ProductPhotoResult? _result;
  bool _busy = false;
  bool _rotating = false;
  String? _error;

  bool get _framed => _scale > 1.001 || _offset != Offset.zero;

  Future<void> _pick(ImageSource source) async {
    setState(() => _error = null);
    XFile? file;
    try {
      // Bounding the capture at 1400px matches the API's own processing cap,
      // and image_picker applies the EXIF rotation while resizing — so the
      // square the manager frames here is the square the API crops.
      file = await _picker.pickImage(
        source: source,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 90,
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.code.contains('denied')
            ? 'Allow camera and photo access in Settings to add a product photo.'
            : 'Could not open the ${source == ImageSource.camera ? 'camera' : 'photo library'}.',
      );
      return;
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = source == ImageSource.camera
            ? 'Could not open the camera on this device. Try uploading from the phone instead.'
            : 'Could not open the photo library. Try taking a picture instead.',
      );
      return;
    }
    if (file == null || !mounted) return;

    try {
      final bytes = await file.readAsBytes();
      final size = await _sizeOf(bytes);
      if (!mounted) return;
      final mime = file.name.toLowerCase().endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';
      setState(() {
        _bytes = bytes;
        _dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
        _imageSize = size;
        _scale = 1;
        _offset = Offset.zero;
        _result = null;
        _stage = _Stage.frame;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _error = 'Could not read that photo. Try another one or retake it.',
      );
    }
  }

  Future<Size> _sizeOf(Uint8List bytes) async {
    final image = await decodeImageFromList(bytes);
    return Size(image.width.toDouble(), image.height.toDouble());
  }

  /// Send the framed square to the API: backdrop off, contrast up, centred on a
  /// transparent 1024 canvas.
  Future<void> _process() async {
    final dataUrl = _dataUrl;
    if (dataUrl == null || _boxSize <= 0 || _imageSize.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final crop = framingCrop(
        boxSize: _boxSize,
        imageWidth: _imageSize.width,
        imageHeight: _imageSize.height,
        scale: _scale,
        offset: _offset,
      );
      final raw = await widget.session.api.post(
        'uploads/product-photo',
        body: {
          'base64Image': dataUrl,
          'folder': 'products',
          'crop': crop.toJson(),
        },
      );
      if (!mounted) return;
      final json = raw is Map
          ? Map<String, dynamic>.from(raw)
          : const <String, dynamic>{};
      final url = '${json['url'] ?? ''}';
      if (url.isEmpty) {
        setState(
          () => _error = 'The photo came back without a URL. Try again.',
        );
        return;
      }
      setState(() {
        _result = ProductPhotoResult(
          url: url,
          transparent: json['transparent'] == true,
          confidence: '${json['confidence'] ?? 'low'}',
          fragments: (json['fragments'] as num?)?.toInt() ?? 1,
          kb:
              (json['kb'] as num?)?.toInt() ??
              (url.startsWith('data:')
                  ? (url.length / 1024 * 0.75).round()
                  : 0),
        );
        _stage = _Stage.review;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.isNetworkFailure
              ? 'Could not reach JadeXpress. Check the connection and try again.'
              : e.message,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not process the photo. Check the connection.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Rotates the framed photo a quarter turn so a sideways shot lands upright
  /// before the cut-out runs.
  Future<void> _rotate({required bool clockwise}) async {
    final bytes = _bytes;
    if (bytes == null || _rotating || _busy) return;
    setState(() {
      _rotating = true;
      _error = null;
    });
    try {
      final rotated = await rotateProductPhoto(bytes, clockwise: clockwise);
      if (!mounted) return;
      final size = await _sizeOf(rotated);
      if (!mounted) return;
      setState(() {
        _bytes = rotated;
        _dataUrl = 'data:image/png;base64,${base64Encode(rotated)}';
        _imageSize = size;
        // The old framing belonged to the old orientation.
        _scale = 1;
        _offset = Offset.zero;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not rotate that photo. Try again.');
      }
    } finally {
      if (mounted) setState(() => _rotating = false);
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    _scaleAtGestureStart = _scale;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_boxSize <= 0 || _imageSize.isEmpty) return;
    final nextScale = (_scaleAtGestureStart * details.scale).clamp(1.0, 4.0);
    final center = Offset(_boxSize / 2, _boxSize / 2);
    setState(() {
      _offset = updateFramingOffset(
        offset: _offset,
        focalFromCenter: details.localFocalPoint - center,
        previousScale: _scale,
        nextScale: nextScale,
        panDelta: details.focalPointDelta,
        boxSize: Size(_boxSize, _boxSize),
        imageSize: _imageSize,
      );
      _scale = nextScale;
    });
  }

  void _setScale(double value) {
    if (_boxSize <= 0 || _imageSize.isEmpty) return;
    final nextScale = value.clamp(1.0, 4.0);
    setState(() {
      _offset = updateFramingOffset(
        offset: _offset,
        focalFromCenter: Offset.zero,
        previousScale: _scale,
        nextScale: nextScale,
        panDelta: Offset.zero,
        boxSize: Size(_boxSize, _boxSize),
        imageSize: _imageSize,
      );
      _scale = nextScale;
    });
  }

  void _resetFrame() {
    setState(() {
      _scale = 1;
      _offset = Offset.zero;
    });
  }

  void _accept() {
    final result = _result;
    if (result == null) return;
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.94,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  JadeIconBox(Icons.camera_alt_outlined, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PRODUCT PHOTO',
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _stage == _Stage.review
                              ? 'Ready to save'
                              : _stage == _Stage.frame
                              ? 'Frame the product'
                              : 'Add a photo',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (widget.productName != null &&
                  widget.productName!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.productName!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.muted, fontSize: 13),
                ),
              ],
              const SizedBox(height: 16),
              if (_error != null) ...[
                InlineError(message: _error!),
                const SizedBox(height: 14),
              ],
              switch (_stage) {
                _Stage.choose => _choose(colors),
                _Stage.frame => _frame(colors),
                _Stage.review => _review(colors),
              },
            ],
          ),
        ),
      ),
    );
  }

  Widget _choose(JadeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ShootGuide(colors: colors),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : () => _pick(ImageSource.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Take a picture'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Upload from the phone'),
        ),
        const SizedBox(height: 14),
        Text(
          'The photo is cleaned up automatically: the surface behind the product '
          'is removed, the colours are lifted and the pack shot is centred on a '
          'transparent $kProductPhotoSpec square, like the rest of the catalogue.',
          style: TextStyle(color: colors.muted, fontSize: 12.5, height: 1.5),
        ),
      ],
    );
  }

  Widget _frame(JadeColors colors) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.shrink();
    final locked = _busy || _rotating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final side = math.min(constraints.maxWidth, 420.0);
            _boxSize = side;
            return ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: SizedBox(
                width: side,
                height: side,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        // One recognizer for both drags and pinches: a single
                        // pointer moves the photo, two fingers zoom about the
                        // point between them.
                        onScaleStart: locked ? null : _onScaleStart,
                        onScaleUpdate: locked ? null : _onScaleUpdate,
                        child: _FramedPhoto(
                          bytes: bytes,
                          side: side,
                          scale: _scale,
                          offset: _offset,
                        ),
                      ),
                    ),
                    const Positioned.fill(child: _FrameGuide()),
                    if (_rotating)
                      const Positioned.fill(
                        child: ColoredBox(
                          color: Color(0x66000000),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        _frameTools(colors, locked: locked),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                'Drag to move · pinch or slide to zoom · keep the whole product inside the square.',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Retake',
              onPressed: locked
                  ? null
                  : () => setState(() => _stage = _Stage.choose),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: locked ? null : _process,
          icon: _busy
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.auto_fix_high_outlined),
          label: Text(
            _busy ? 'Removing the background…' : 'Remove background & enhance',
          ),
        ),
      ],
    );
  }

  /// Zoom slider plus rotate/reset tools, so framing a shot does not depend on
  /// a two-finger pinch working first time.
  Widget _frameTools(JadeColors colors, {required bool locked}) {
    final zoom = _scale.clamp(1.0, 4.0);
    return Column(
      children: [
        Row(
          children: [
            Text(
              'ZOOM',
              style: TextStyle(
                color: colors.muted,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Slider(
                value: zoom,
                min: 1,
                max: 4,
                onChanged: locked || _boxSize <= 0 ? null : _setScale,
              ),
            ),
            SizedBox(
              width: 40,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '${zoom.toStringAsFixed(1)}×',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: colors.primary,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: _FrameTool(
                icon: Icons.rotate_left_rounded,
                label: 'Rotate left',
                onTap: locked ? null : () => _rotate(clockwise: false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _FrameTool(
                icon: Icons.rotate_right_rounded,
                label: 'Rotate right',
                onTap: locked ? null : () => _rotate(clockwise: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _FrameTool(
                icon: Icons.center_focus_strong_outlined,
                label: 'Reset frame',
                onTap: locked || !_framed ? null : _resetFrame,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _review(JadeColors colors) {
    final result = _result;
    final bytes = result == null ? null : _decodeInline(result.url);
    final size = result == null || result.kb <= 0 ? '' : '${result.kb} KB · ';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Checkerboard so "transparent" is something the manager can see rather
        // than take on faith.
        Center(
          child: Container(
            width: 220,
            height: 220,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: colors.line),
              color: colors.surfaceAlt,
            ),
            clipBehavior: Clip.antiAlias,
            child: result == null
                ? const SizedBox.shrink()
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      const _Checkerboard(),
                      if (bytes != null)
                        Image.memory(
                          bytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        )
                      else
                        // Cloudinary URLs are the production path — the cut-out
                        // is remote, so preview it over the checkerboard.
                        Image.network(
                          result.url,
                          fit: BoxFit.contain,
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                              ? child
                              : const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                          errorBuilder: (_, _, _) => Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: 30,
                              color: colors.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 16),
        if (result != null && !result.isClean)
          InlineWarning(
            message: !result.transparent
                ? 'No plain backdrop could be removed from this photo, so it was '
                      'enhanced but kept square and solid. Shoot the product on a plain '
                      'light surface for a transparent card like the others.'
                : result.fragments > 1
                ? 'The cut-out came back in ${result.fragments} separate pieces, so the '
                      'frame held more than the product. Move the other things aside, or '
                      'drag the square so only the pack is inside it.'
                : 'The product and the surface it stood on were close in colour, so '
                      'the cut-out may have eaten part of the pack. Shooting on a plain, '
                      'contrasting surface gives a cleaner card.',
            title: 'This one may need a retake',
          )
        else if (result != null)
          _OkLine(
            text: 'Background removed and enhanced · $size$kProductPhotoSpec',
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _accept,
          icon: const Icon(Icons.check),
          label: const Text('Use this photo'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => setState(() => _stage = _Stage.choose),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Take another'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() => _stage = _Stage.frame),
          child: const Text('Adjust the framing'),
        ),
      ],
    );
  }

  static Uint8List? _decodeInline(String url) {
    if (!url.startsWith('data:')) return null;
    final comma = url.indexOf(',');
    if (comma < 0) return null;
    try {
      return base64Decode(url.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }
}

/// The photo, positioned exactly as [framingCrop] will read it.
class _FramedPhoto extends StatelessWidget {
  const _FramedPhoto({
    required this.bytes,
    required this.side,
    required this.scale,
    required this.offset,
  });

  final Uint8List bytes;
  final double side;
  final double scale;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: offset,
      child: Transform.scale(
        scale: scale,
        child: Image.memory(
          bytes,
          width: side,
          height: side,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}

/// Corner brackets and a rule-of-thirds grid drawn over the framing square,
/// with the area the crop will throw away dimmed.
class _FrameGuide extends StatelessWidget {
  const _FrameGuide();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(child: CustomPaint(painter: _GuidePainter()));
  }
}

class _GuidePainter extends CustomPainter {
  const _GuidePainter();

  static const _inset = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    // The phone's own viewfinder is a full-bleed rectangle; only the middle
    // square survives the crop, so dim the bands top and bottom.
    final side = math.min(size.width, size.height);
    final bandH = (size.height - side) / 2;
    final scrim = Paint()..color = Colors.black.withValues(alpha: 0.42);
    if (bandH > 0) {
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, bandH), scrim);
      canvas.drawRect(
        Rect.fromLTWH(0, size.height - bandH, size.width, bandH),
        scrim,
      );
    }

    final square = Rect.fromLTWH((size.width - side) / 2, bandH, side, side);
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final dx = square.left + side * i / 3;
      final dy = square.top + side * i / 3;
      canvas.drawLine(Offset(dx, square.top), Offset(dx, square.bottom), grid);
      canvas.drawLine(Offset(square.left, dy), Offset(square.right, dy), grid);
    }

    // Corner brackets: the frame reads as a viewport, not a photo.
    final bracket = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final arm = side * 0.11;
    for (final corner in [
      square.topLeft,
      square.topRight,
      square.bottomLeft,
      square.bottomRight,
    ]) {
      final sx = corner.dx < square.center.dx ? 1 : -1;
      final sy = corner.dy < square.center.dy ? 1 : -1;
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx + sx * arm, corner.dy)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx, corner.dy + sy * arm),
        bracket,
      );
    }
    // Keep the guide from hiding the inset the API's own canvas leaves.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        square.deflate(_inset),
        const Radius.circular(14),
      ),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _GuidePainter oldDelegate) => false;
}

/// What to shoot on — the single biggest determinant of a clean cut-out.
class _ShootGuide extends StatelessWidget {
  const _ShootGuide({required this.colors});

  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SHOOT IT SO IT CUTS OUT CLEANLY',
            style: TextStyle(
              color: colors.muted,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 10),
          for (final tip in const [
            (
              'looks_outlined',
              'A plain, light surface — a white table or paper.',
            ),
            (
              'contrast_outlined',
              'Contrast: a pale pack on a pale table blurs together.',
            ),
            (
              'crop_free_outlined',
              'Fill the frame, product upright, nothing beside it.',
            ),
            (
              'lightbulb_outline',
              'Daylight or a lamp from the front, not a shadow above.',
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_iconFor(tip.$1), size: 17, color: colors.primaryStrong),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      tip.$2,
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static IconData _iconFor(String name) => switch (name) {
    'looks_outlined' => Icons.looks_outlined,
    'contrast_outlined' => Icons.contrast_outlined,
    'crop_free_outlined' => Icons.crop_free_outlined,
    _ => Icons.lightbulb_outline,
  };
}

/// One of the framing tools under the canvas (rotate, reset).
class _FrameTool extends StatelessWidget {
  const _FrameTool({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final enabled = onTap != null;
    final accent = enabled ? colors.primary : colors.muted;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: accent),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: enabled
                        ? colors.text
                        : colors.muted.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OkLine extends StatelessWidget {
  const _OkLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Row(
      children: [
        Icon(Icons.verified_outlined, size: 18, color: colors.primaryStrong),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: colors.muted, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}

/// Transparency shown as a checkerboard when the browser has no inline copy of
/// the processed PNG (a Cloudinary URL, for example).
class _Checkerboard extends StatelessWidget {
  const _Checkerboard();

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return CustomPaint(
      painter: _CheckerPainter(
        light: colors.surface,
        dark: colors.surfaceAlt,
        line: colors.line,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _CheckerPainter extends CustomPainter {
  const _CheckerPainter({
    required this.light,
    required this.dark,
    required this.line,
  });

  final Color light;
  final Color dark;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 16.0;
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = 0; x * cell < size.width; x++) {
        final paint = Paint()..color = (x + y).isEven ? light : dark;
        canvas.drawRect(
          Rect.fromLTWH(x * cell.toDouble(), y * cell.toDouble(), cell, cell),
          paint,
        );
      }
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(covariant _CheckerPainter oldDelegate) => false;
}
