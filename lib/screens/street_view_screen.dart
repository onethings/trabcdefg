// lib/screens/street_view_screen.dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:trabcdefg/models/kartaview_photo.dart';
import 'package:trabcdefg/services/feedback.dart';
import 'package:trabcdefg/services/kartaview_service.dart';
import 'package:trabcdefg/src/utils/glass_settings.dart';
import 'package:trabcdefg/src/utils/street_walk.dart';
import 'package:url_launcher/url_launcher.dart';

/// The viewer's horizontal field of view. The whole page rotates on it: a
/// drag of one screen width turns the view by this many degrees.
const double _kStreetViewFieldOfView = 70;

/// How far the view may tilt away from the horizon before the sphere's poles
/// stretch too far.
const double _kStreetViewMaxPitch = 22;

/// Full-page street view over KartaView's crowdsourced photos.
///
/// Opens on the photo nearest the vehicle, then walks the street arrow by
/// arrow, like Google's street view does. KartaView's read API is keyless, so
/// nothing has to be registered for this screen to work; the photos are drawn
/// as they are, under KartaView's CC BY-SA 4.0 licence.
class StreetViewScreen extends StatefulWidget {
  final double latitude;
  final double longitude;
  final String? deviceName;

  /// The photo source; tests hand in a fake, the app lets it make its own.
  final KartaViewService? service;

  const StreetViewScreen({super.key, required this.latitude, required this.longitude, this.deviceName, this.service});

  @override
  State<StreetViewScreen> createState() => _StreetViewScreenState();
}

enum _StreetViewPhase { loading, ready, noCoverage, failed }

class _StreetViewScreenState extends State<StreetViewScreen> {
  late final KartaViewService _service = widget.service ?? KartaViewService();
  final Map<String, List<KartaViewPhoto>> _nearbyCache = {};

  _StreetViewPhase _phase = _StreetViewPhase.loading;

  KartaViewPhoto? _photo;
  ui.Image? _image;
  bool _imageLoading = false;
  bool _stepping = false;

  /// Photos behind the current one, newest last: the ‹ arrow pops it.
  final List<KartaViewPhoto> _history = [];

  /// Photos already walked through, so › never doubles back onto them.
  final Set<String> _visited = {};

  /// Photos whose file is gone: one dead frame must not stop the walk, but it
  /// must not be offered again either.
  final Set<String> _dead = {};

  /// Where the › arrow would walk to, best first. The first frame that loads
  /// is taken; the rest are there so one unreadable file does not dead-end
  /// the street.
  List<KartaViewPhoto> _nextSteps = [];

  KartaViewPhoto? get _nextPhoto => _nextSteps.isEmpty ? null : _nextSteps.first;

  /// Look direction: degrees clockwise from the current photo's heading, and
  /// the tilt up or down from its horizon.
  double _yaw = 0;
  double _pitch = 0;

  /// Dragged offset inside a flat photo, in pixels.
  Offset _pan = Offset.zero;

  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_openNearest());
  }

  @override
  void dispose() {
    _image?.dispose();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  bool get _wraps {
    final image = _image;
    return _photo?.isPanorama == true && image != null && image.width / image.height >= 1.7;
  }

  Future<void> _openNearest() async {
    setState(() {
      _phase = _StreetViewPhase.loading;
      _photo = null;
      _history.clear();
      _visited.clear();
      _dead.clear();
      _nextSteps = [];
      _yaw = 0;
      _pitch = 0;
      _pan = Offset.zero;
    });

    try {
      // The unfiltered search leaves 360° photos out, so ask for those too and
      // open on one when a street has them: a panorama is the street view, a
      // flat photo is only its front.
      final photos = [...await _nearbyAt(widget.latitude, widget.longitude, panoramasOnly: true), ...await _nearbyAt(widget.latitude, widget.longitude)];
      if (!mounted) return;
      if (photos.isEmpty) {
        setState(() => _phase = _StreetViewPhase.noCoverage);
        return;
      }
      // A frame whose file is gone must not dead-end the screen: walk down
      // the list until one of them loads.
      for (final photo in photos) {
        if (!mounted) return;
        if (await _enter(photo)) return;
        _dead.add(photo.id);
      }
      if (mounted) setState(() => _phase = _StreetViewPhase.failed);
    } catch (error) {
      debugPrint('KartaView lookup failed: $error');
      if (mounted) setState(() => _phase = _StreetViewPhase.failed);
    }
  }

  Future<List<KartaViewPhoto>> _nearbyAt(double latitude, double longitude, {bool panoramasOnly = false}) {
    final key = '${latitude.toStringAsFixed(5)},${longitude.toStringAsFixed(5)}${panoramasOnly ? ':360' : ''}';
    final cached = _nearbyCache[key];
    if (cached != null) return Future.value(cached);
    return _service.nearbyPhotos(latitude, longitude, projection: panoramasOnly ? 'SPHERE' : null).then((photos) {
      _nearbyCache[key] = photos;
      return photos;
    });
  }

  /// The photos around a frame: its street's own search, falling back to the
  /// panorama search when the street only has 360° photos.
  Future<List<KartaViewPhoto>> _nearbyAround(KartaViewPhoto photo) async {
    final photos = await _nearbyAt(photo.latitude, photo.longitude);
    if (photos.isNotEmpty) return photos;
    return _nearbyAt(photo.latitude, photo.longitude, panoramasOnly: true);
  }

  /// Shows [photo], or reports why it could not be shown. The caller decides
  /// what a failure means: opening walks on to the next nearest frame, a step
  /// tries the next one in its plan.
  Future<bool> _enter(KartaViewPhoto photo) async {
    final generation = ++_generation;
    setState(() {
      _photo = photo;
      _imageLoading = true;
      _yaw = 0;
      _pitch = 0;
      _pan = Offset.zero;
    });

    final url = photo.imageUrl;
    if (url == null) {
      setState(() => _imageLoading = false);
      return false;
    }

    try {
      final image = await _loadImage(url);
      if (!mounted || generation != _generation) {
        image.dispose();
        return false;
      }
      final previous = _image;
      setState(() {
        _image = image;
        _imageLoading = false;
        _phase = _StreetViewPhase.ready;
      });
      // The drawn picture keeps its own handle on the pixels, so dropping
      // this one frees the previous frame without pulling it from under the
      // canvas.
      previous?.dispose();
      unawaited(_prepareNext());
      return true;
    } catch (error) {
      debugPrint('KartaView photo could not be shown: $error');
      if (!mounted || generation != _generation) return false;
      setState(() => _imageLoading = false);
      return false;
    }
  }

  Future<ui.Image> _loadImage(String url) async {
    final Uint8List bytes = await _service.imageBytes(url);
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    try {
      final ui.FrameInfo frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  /// Works out where › would walk to, so the arrow lights up before it is
  /// pressed. The lookup is cached per photo, so stepping back and forth does
  /// not ask the API again.
  Future<void> _prepareNext() async {
    final photo = _photo;
    if (photo == null) return;
    try {
      final photos = await _nearbyAround(photo);
      if (!mounted || _photo?.id != photo.id) return;
      final steps = rankedStepsOnFoot(from: photo, direction: _walkDirection(photo), candidates: photos, visited: {..._visited, ..._dead});
      setState(() => _nextSteps = steps);
    } catch (error) {
      debugPrint('KartaView step lookup failed: $error');
    }
  }

  /// The bearing the camera is walking on: its compass when the device had
  /// one, else the direction it came from.
  double _walkDirection(KartaViewPhoto photo) {
    final double? heading = photo.heading;
    if (heading != null) return heading;
    final KartaViewPhoto? anchor = _history.isNotEmpty ? _history.last : null;
    if (anchor != null) return bearingDegrees(anchor.latitude, anchor.longitude, photo.latitude, photo.longitude);
    return bearingDegrees(widget.latitude, widget.longitude, photo.latitude, photo.longitude);
  }

  /// Walks one frame ahead: the planned steps in order, taking the first one
  /// that loads, and telling the user when the street ends here.
  Future<void> _stepForward() async {
    if (_stepping) return;
    final KartaViewPhoto? from = _photo;
    if (from == null || _phase != _StreetViewPhase.ready) return;

    _stepping = true;
    try {
      List<KartaViewPhoto> steps = _nextSteps;
      if (steps.isEmpty) {
        final photos = await _nearbyAround(from);
        if (!mounted) return;
        steps = rankedStepsOnFoot(from: from, direction: _walkDirection(from), candidates: photos, visited: {..._visited, ..._dead});
      }

      for (final target in steps) {
        _nextSteps = [];
        if (await _enter(target)) {
          _history.add(from);
          _visited.add(from.id);
          return;
        }
        if (!mounted) return;
        _dead.add(target.id);
        // The frame we came from stays on screen while the next one is tried.
        _photo = from;
        setState(() {});
      }

      if (!mounted) return;
      _nextSteps = [];
      FeedbackService.info('streetViewNoMorePhotos'.tr, context: context);
      unawaited(_prepareNext());
    } catch (error) {
      debugPrint('KartaView step failed: $error');
    } finally {
      _stepping = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _stepBack() async {
    if (_stepping || _history.isEmpty) return;
    final KartaViewPhoto? from = _photo;
    final KartaViewPhoto target = _history.last;

    _stepping = true;
    try {
      _nextSteps = [];
      if (await _enter(target)) {
        _history.removeLast();
        return;
      }
      if (!mounted) return;
      _photo = from;
      FeedbackService.error('streetViewLoadFailed'.tr, context: context);
      unawaited(_prepareNext());
    } catch (error) {
      debugPrint('KartaView step back failed: $error');
    } finally {
      _stepping = false;
      if (mounted) setState(() {});
    }
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final ui.Image? image = _image;
    if (image == null) return;
    final Size size = MediaQuery.sizeOf(context);

    if (_wraps) {
      final double rate = _kStreetViewFieldOfView / math.max(1.0, size.width);
      setState(() {
        _yaw = (_yaw - details.delta.dx * rate) % 360;
        _pitch = math.max(-_kStreetViewMaxPitch, math.min(_kStreetViewMaxPitch, _pitch + details.delta.dy * rate));
      });
      return;
    }

    // A flat photo has no sphere to rotate on: the drag pans the picture up to
    // its own edges.
    final double scale = math.max(size.width / image.width, size.height / image.height);
    final double maxX = math.max(0.0, (image.width * scale - size.width) / 2);
    final double maxY = math.max(0.0, (image.height * scale - size.height) / 2);
    setState(() {
      _pan = Offset(math.max(-maxX, math.min(maxX, _pan.dx + details.delta.dx)), math.max(-maxY, math.min(maxY, _pan.dy + details.delta.dy)));
    });
  }

  void _showAgain() => unawaited(_openNearest());

  /// KartaView's own map, for browsing coverage beyond this vehicle's point.
  Future<void> _openOnWebsite() async {
    final Uri uri = Uri.https('kartaview.org', '/map', {'lat': widget.latitude.toStringAsFixed(6), 'lng': widget.longitude.toStringAsFixed(6), 'zoom': '18'});
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (error) {
      debugPrint('KartaView website could not be opened: $error');
      if (mounted) FeedbackService.error('sharedError'.tr, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double top = MediaQuery.paddingOf(context).top;
    final double bottom = MediaQuery.paddingOf(context).bottom;
    final bool hasPhoto = _photo != null && _phase == _StreetViewPhase.ready;

    // The page is black, so the status bar needs light icons of its own.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _buildViewer(),
            if (_phase == _StreetViewPhase.loading || (_imageLoading && _image == null)) const Center(child: CircularProgressIndicator(color: Colors.white70)),
            if (hasPhoto) ...[
              Positioned(left: 12, right: 12, top: top + 8, child: _buildTopBar()),
              Positioned(left: 10, right: 10, top: 0, bottom: 0, child: _buildStepArrows()),
              Positioned(left: 16, right: 16, bottom: bottom + 16, child: _buildInfoPill()),
              if (_imageLoading)
                Positioned(
                  top: top + 62,
                  right: 16,
                  child: const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)),
                ),
            ],
            if (_phase == _StreetViewPhase.noCoverage)
              _buildNotice(
                icon: Icons.photo_camera_outlined,
                title: 'streetViewNoCoverage'.tr,
                hint: 'streetViewNoCoverageHint'.tr,
                actions: [
                  TextButton(onPressed: _openOnWebsite, child: Text('streetViewOpenInBrowser'.tr)),
                  TextButton(onPressed: _showAgain, child: Text('sharedRetry'.tr)),
                ],
              ),
            if (_phase == _StreetViewPhase.failed)
              _buildNotice(
                icon: Icons.error_outline_rounded,
                title: 'streetViewLoadFailed'.tr,
                actions: [TextButton(onPressed: _showAgain, child: Text('sharedRetry'.tr))],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewer() {
    final ui.Image? image = _image;
    if (image == null) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: _onPanUpdate,
      child: CustomPaint(
        painter: _StreetViewPainter(image: image, wraps: _wraps, heading: _photo?.heading ?? 0, yaw: _yaw, pitch: _pitch, pan: _pan),
        isComplex: true,
        willChange: true,
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      children: [
        GlassButton(
          icon: const Icon(CupertinoIcons.xmark),
          iconSize: 18,
          width: 46,
          height: 46,
          label: 'sharedDone'.tr,
          useOwnLayer: true,
          settings: mapGlassSettings(context),
          onTap: () => Navigator.of(context).pop(),
        ),
        const Spacer(),
      ],
    );
  }

  Widget _buildStepArrows() {
    final bool forward = _nextPhoto != null && !_stepping;
    final bool back = _history.isNotEmpty && !_stepping;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        GlassButton(
          icon: const Icon(CupertinoIcons.chevron_left),
          iconSize: 20,
          width: 48,
          height: 48,
          label: 'streetViewPreviousPhoto'.tr,
          enabled: back,
          useOwnLayer: true,
          settings: mapGlassSettings(context),
          onTap: () => unawaited(_stepBack()),
        ),
        GlassButton(
          icon: const Icon(CupertinoIcons.chevron_right),
          iconSize: 20,
          width: 48,
          height: 48,
          label: 'streetViewNextPhoto'.tr,
          enabled: forward,
          useOwnLayer: true,
          settings: mapGlassSettings(context),
          onTap: () => unawaited(_stepForward()),
        ),
      ],
    );
  }

  Widget _buildInfoPill() {
    final KartaViewPhoto? photo = _photo;
    final DateTime? taken = photo?.takenAt;
    final String date = taken == null ? '' : DateFormat.yMd().format(taken.toLocal());
    final String? name = widget.deviceName;

    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(16)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (name != null && name.isNotEmpty)
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            Text(
              [if (date.isNotEmpty) date, 'streetViewCredit'.tr].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotice({required IconData icon, required String title, String? hint, required List<Widget> actions}) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        constraints: const BoxConstraints(maxWidth: 360),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: Colors.white70),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
              ),
            ],
            const SizedBox(height: 4),
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: actions),
          ],
        ),
      ),
    );
  }
}

/// Draws one KartaView photo across the whole page.
///
/// A 360° photo is projected onto a sphere: the screen is a grid of rays off
/// the camera, each ray lands on the equirectangular image, and the grid is
/// drawn as one textured mesh. That keeps the horizon curved and straight
/// lines straight, which a stretched strip would not. A flat photo is simply
/// drawn filler-cropped and panned by the drag.
class _StreetViewPainter extends CustomPainter {
  final ui.Image image;
  final bool wraps;
  final double heading;
  final double yaw;
  final double pitch;
  final Offset pan;

  const _StreetViewPainter({required this.image, required this.wraps, required this.heading, required this.yaw, required this.pitch, required this.pan});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (wraps && image.width / image.height >= 1.7) {
      _paintSphere(canvas, size);
    } else {
      _paintFlat(canvas, size);
    }
    canvas.restore();
  }

  void _paintFlat(Canvas canvas, Size size) {
    final double scale = math.max(size.width / image.width, size.height / image.height);
    final double width = image.width * scale;
    final double height = image.height * scale;
    final Paint paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..isAntiAlias = true;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH((size.width - width) / 2 + pan.dx, (size.height - height) / 2 + pan.dy, width, height),
      paint,
    );
  }

  void _paintSphere(Canvas canvas, Size size) {
    const int columns = 40;
    const int rows = 64;

    final double imageWidth = image.width.toDouble();
    final double imageHeight = image.height.toDouble();
    final double halfTan = math.tan(_kStreetViewFieldOfView * math.pi / 360);
    final double yawRad = yaw * math.pi / 180;
    final double pitchRad = pitch * math.pi / 180;
    final double cosYaw = math.cos(yawRad);
    final double sinYaw = math.sin(yawRad);
    final double cosPitch = math.cos(pitchRad);
    final double sinPitch = math.sin(pitchRad);

    // Camera basis: +z is north, +x is east, +y is up.
    final double forwardX = sinYaw * cosPitch;
    final double forwardY = sinPitch;
    final double forwardZ = cosYaw * cosPitch;
    final double rightX = cosYaw;
    final double rightZ = -sinYaw;
    final double upX = forwardY * rightZ;
    final double upY = forwardZ * rightX - forwardX * rightZ;
    final double upZ = -forwardY * rightX;

    // Every texture column is laid out next to the view centre, so a mesh cell
    // never jumps across the seam where the panorama wraps.
    final double centreU = _fraction(0.5 + (yaw - heading) / 360) * imageWidth;

    final int vertexCount = (columns + 1) * (rows + 1);
    final Float32List positions = Float32List(vertexCount * 2);
    final Float32List textures = Float32List(vertexCount * 2);

    for (int row = 0; row <= rows; row++) {
      final double sy = size.height * row / rows;
      final double ny = (0.5 - sy / size.height) * 2 * halfTan * (size.height / size.width);
      for (int column = 0; column <= columns; column++) {
        final double sx = size.width * column / columns;
        final double nx = (sx / size.width - 0.5) * 2 * halfTan;

        double dx = forwardX + nx * rightX + ny * upX;
        double dy = forwardY + ny * upY;
        double dz = forwardZ + nx * rightZ + ny * upZ;
        final double length = math.sqrt(dx * dx + dy * dy + dz * dz);
        if (length > 0) {
          dx /= length;
          dy /= length;
          dz /= length;
        }

        final double lat = math.asin(math.max(-1.0, math.min(1.0, dy))) * 180 / math.pi;
        final double lon = math.atan2(dx, dz) * 180 / math.pi;

        final double u = _fraction(0.5 + (lon - heading) / 360) * imageWidth;
        final int index = (row * (columns + 1) + column) * 2;
        positions[index] = sx;
        positions[index + 1] = sy;
        textures[index] = centreU + _wrapHalfSpan(u - centreU, imageWidth);
        textures[index + 1] = math.max(0.0, math.min(1.0, 0.5 - lat / 180)) * imageHeight;
      }
    }

    final Uint16List indices = Uint16List(columns * rows * 6);
    int cursor = 0;
    for (int row = 0; row < rows; row++) {
      for (int column = 0; column < columns; column++) {
        final int topLeft = row * (columns + 1) + column;
        final int topRight = topLeft + 1;
        final int bottomLeft = topLeft + columns + 1;
        final int bottomRight = bottomLeft + 1;
        indices[cursor++] = topLeft;
        indices[cursor++] = topRight;
        indices[cursor++] = bottomLeft;
        indices[cursor++] = topRight;
        indices[cursor++] = bottomRight;
        indices[cursor++] = bottomLeft;
      }
    }

    final ui.Vertices vertices = ui.Vertices.raw(ui.VertexMode.triangles, positions, textureCoordinates: textures, indices: indices);
    final Paint paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..shader = ui.ImageShader(image, ui.TileMode.repeated, ui.TileMode.clamp, Matrix4.identity().storage);
    canvas.drawVertices(vertices, BlendMode.modulate, paint);
  }

  static double _fraction(double value) {
    final double wrapped = value % 1;
    return wrapped < 0 ? wrapped + 1 : wrapped;
  }

  /// [value] wrapped to the span half an image width either side of zero.
  static double _wrapHalfSpan(double value, double imageWidth) {
    final double half = imageWidth / 2;
    final double wrapped = (value + half) % imageWidth;
    return (wrapped < 0 ? wrapped + imageWidth : wrapped) - half;
  }

  @override
  bool shouldRepaint(_StreetViewPainter oldDelegate) {
    return oldDelegate.image != image || oldDelegate.wraps != wraps || oldDelegate.heading != heading || oldDelegate.yaw != yaw || oldDelegate.pitch != pitch || oldDelegate.pan != pan;
  }
}
