import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_container/liquid_glass_container.dart';

/// 20 logical-px checkerboard; [phase] shifts the grid horizontally so tests
/// can force a backdrop content change.
class _CheckerboardPainter extends CustomPainter {
  _CheckerboardPainter([this.phase = 0]);

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 20.0;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final grey = Paint()..color = const Color(0xFFBFBFBF);
    final dx = phase % (2 * cell);
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = (y.isEven ? 1 : 0) - 2; x * cell + dx < size.width; x += 2) {
        canvas.drawRect(
          Rect.fromLTWH(x * cell + dx, y * cell, cell, cell),
          grey,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerboardPainter oldDelegate) =>
      oldDelegate.phase != phase;
}

/// Movable glass over a phase-shiftable checkerboard, driven from tests via
/// the state exposed by [find.byType].
class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  Offset pos = const Offset(200, 200);
  double phase = 0;

  void move(Offset p) => setState(() => pos = p);
  void shiftBackdrop() => setState(() => phase += 20);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: GlassBackdropScope(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _CheckerboardPainter(phase)),
            Positioned(
              left: pos.dx,
              top: pos.dy,
              child: const LiquidGlassContainer(width: 200, height: 200),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Draws a caller-owned (possibly mutated in place) path; [rev] forces the
/// repaint.
class _PathPainter extends CustomPainter {
  _PathPainter(this.path, this.rev);

  final Path path;
  final int rev;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(path, Paint()..color = const Color(0xFF2244AA));
  }

  @override
  bool shouldRepaint(_PathPainter oldDelegate) => oldDelegate.rev != rev;
}

Future<void> _setUp(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(600, 600));
  tester.view.physicalSize = const Size(1200, 1200);
  tester.view.devicePixelRatio = 2.0;
  await tester.runAsync(LiquidGlassContainer.precache);
}

RenderGlassScope _scope(WidgetTester tester) =>
    tester.renderObject<RenderGlassScope>(find.byType(GlassBackdropScope));

_HarnessState _harness(WidgetTester tester) =>
    tester.state<_HarnessState>(find.byType(_Harness));

/// Red left of [splitX] (logical px), blue right of it.
class _SplitPainter extends CustomPainter {
  _SplitPainter(this.splitX);

  final double splitX;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, splitX, size.height),
      Paint()..color = const Color(0xFFFF0000),
    );
    canvas.drawRect(
      Rect.fromLTRB(splitX, 0, size.width, size.height),
      Paint()..color = const Color(0xFF0000FF),
    );
  }

  @override
  bool shouldRepaint(_SplitPainter oldDelegate) {
    return oldDelegate.splitX != splitX;
  }
}

/// Glass that passes the backdrop through unchanged: no refraction, blur,
/// tint, or shadow.
const _clearGlass = LiquidGlassSettings(
  thickness: 0,
  blurRadius: 0,
  tint: Color(0x00000000),
  shadowIntensity: 0,
);

/// RGBA of the first [RepaintBoundary], at logical resolution.
class _Snapshot {
  _Snapshot(this.data, this.width);

  final ByteData data;
  final int width;

  int red(int x, int y) {
    return data.getUint8((y * width + x) * 4);
  }

  int blue(int x, int y) {
    return data.getUint8((y * width + x) * 4 + 2);
  }
}

Future<_Snapshot> _snapshot(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await tester.runAsync(() {
    return boundary.toImage();
  });
  if (image == null) {
    fail('no snapshot image');
  }
  final data = await tester.runAsync(() {
    return image.toByteData(format: ui.ImageByteFormat.rawRgba);
  });
  if (data == null) {
    fail('no snapshot data');
  }
  return _Snapshot(data, image.width);
}

void main() {
  testWidgets('glass renders without errors (strong params)', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                const Center(
                  child: LiquidGlassContainer(
                    width: 300,
                    height: 200,
                    settings: LiquidGlassSettings(
                      thickness: 40,
                      dispersion: 30,
                      blurRadius: 30, // 60 device px at dpr 2
                      tint: Color(0x33FF8800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(_scope(tester).hasBackdrop, isTrue);
  });

  testWidgets('child renders centered and receives taps', (tester) async {
    await _setUp(tester);
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                Center(
                  child: LiquidGlassContainer(
                    child: TextButton(
                      onPressed: () => tapped++,
                      child: const Text('press'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('press'), findsOneWidget);
    // pane wraps the child, centered at the surface center
    expect(tester.getCenter(find.byType(TextButton)), const Offset(300, 300));
    await tester.tap(find.byType(TextButton));
    expect(tapped, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('container sizing: wraps child + padding, expands childless', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                const Center(
                  child: LiquidGlassContainer(
                    padding: EdgeInsets.all(20),
                    child: SizedBox(width: 100, height: 50),
                  ),
                ),
                const Positioned(
                  left: 0,
                  top: 0,
                  width: 300,
                  height: 240,
                  child: LiquidGlassContainer(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final panes = find.byType(LiquidGlassContainer);
    expect(tester.getSize(panes.first), const Size(140, 90));
    expect(tester.getSize(panes.last), const Size(300, 240));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scope settings are inherited and overridden field-wise', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            settings: const LiquidGlassSettings(thickness: 42, dispersion: 12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                const Center(
                  child: LiquidGlassContainer(
                    width: 200,
                    height: 200,
                    settings: LiquidGlassSettings(dispersion: 3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final pane = tester.renderObject<RenderLiquidGlassContainer>(
      find.byType(LiquidGlassContainer),
    );
    expect(pane.settings.thickness, 42); // from the scope
    expect(pane.settings.dispersion, 3); // container override wins
    expect(
      pane.settings.indexOfRefraction,
      LiquidGlassSettings.defaults.indexOfRefraction,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pane hit-tests its shape: absorbs inside, corners pass', (
    tester,
  ) async {
    await _setUp(tester);
    var behind = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => behind++,
                ),
                const Center(
                  child: LiquidGlassContainer(width: 200, height: 200),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // pane interior absorbs the tap
    await tester.tapAt(const Offset(300, 300));
    expect(behind, 0);
    // pane corner (outside the superellipse outline) passes through
    await tester.tapAt(const Offset(202, 202));
    expect(behind, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('static backdrop capture is reused while glass moves', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(const _Harness());
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;
    expect(genBefore, greaterThan(0));

    // glass moves every frame, but the checkerboard is unchanged, so the
    // capture (and generation) must be reused
    final h = _harness(tester);
    for (var i = 0; i < 30; i++) {
      h.move(Offset(100.0 + i * 3, 150.0 + i * 2));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scope.generation, genBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backdrop content change bumps the capture generation', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(const _Harness());
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;
    _harness(tester).shiftBackdrop();
    await tester.pump();
    await tester.pump();
    expect(scope.generation, greaterThan(genBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('texture strategy follows backdrop churn', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(const _Harness());
    await tester.pump();
    final scope = _scope(tester);
    // the very first capture counts as a bump, so churn mode starts on
    expect(scope.isChurning, isTrue);

    // a long stretch of stable repaints (moving glass) settles it back to
    // the shared full-scope textures
    final h = _harness(tester);
    for (var i = 0; i < 40; i++) {
      h.move(Offset(100.0 + i * 2, 150.0 + i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scope.isChurning, isFalse);

    // a backdrop content change flips it back to crop mode
    h.shiftBackdrop();
    await tester.pump();
    expect(scope.isChurning, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lower glass shows through an overlapping pane', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _CheckerboardPainter()),
                  // strongly tinted pane below, clear pane on top
                  const Positioned(
                    left: 100,
                    top: 100,
                    child: LiquidGlassContainer(
                      width: 200,
                      height: 200,
                      settings: LiquidGlassSettings(
                        blurRadius: 20, // 40 device px at dpr 2
                        tint: Color(0x99FF6600),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 220,
                    top: 140,
                    child: LiquidGlassContainer(width: 200, height: 200),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int channel(int x, int y, int c) =>
        data!.getUint8((y * image!.width + x) * 4 + c);
    // inside the overlap (interior of both panes): the top pane must refract
    // the orange pane beneath it, so red must clearly dominate blue
    final rOverlap = channel(265, 230, 0), bOverlap = channel(265, 230, 2);
    expect(rOverlap - bOverlap, greaterThan(30));
    // top pane's non-overlapping interior stays untinted checkerboard
    final rPlain = channel(390, 230, 0), bPlain = channel(390, 230, 2);
    expect((rPlain - bPlain).abs(), lessThan(10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('lower pane child is sampled through an overlapping pane', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _CheckerboardPainter()),
                  // lower pane filled by an opaque red child
                  Positioned(
                    left: 100,
                    top: 100,
                    child: LiquidGlassContainer(
                      width: 200,
                      height: 200,
                      child: Container(color: const Color(0xFFFF0000)),
                    ),
                  ),
                  const Positioned(
                    left: 220,
                    top: 140,
                    child: LiquidGlassContainer(width: 200, height: 200),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int channel(int x, int y, int c) =>
        data!.getUint8((y * image!.width + x) * 4 + c);
    // interior of the top pane over the red child: the child must show
    // through the upper glass
    final rOverlap = channel(280, 250, 0), bOverlap = channel(280, 250, 2);
    expect(rOverlap - bOverlap, greaterThan(60));
    // top pane's interior past the lower pane stays neutral checkerboard
    final rPlain = channel(390, 230, 0), bPlain = channel(390, 230, 2);
    expect((rPlain - bPlain).abs(), lessThan(10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('child content change refreshes what the upper pane shows', (
    tester,
  ) async {
    await _setUp(tester);
    var childColor = const Color(0xFFFF0000);
    late StateSetter setColor;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _CheckerboardPainter()),
                  Positioned(
                    left: 100,
                    top: 100,
                    child: LiquidGlassContainer(
                      width: 200,
                      height: 200,
                      child: StatefulBuilder(
                        builder: (context, setState) {
                          setColor = setState;
                          return Container(color: childColor);
                        },
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 220,
                    top: 140,
                    child: LiquidGlassContainer(width: 200, height: 200),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    setColor(() => childColor = const Color(0xFF0000FF));
    await tester.pump();
    await tester.pump();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int channel(int x, int y, int c) =>
        data!.getUint8((y * image!.width + x) * 4 + c);
    // the upper pane must show the child's new blue, not a stale red crop
    final r = channel(280, 250, 0), b = channel(280, 250, 2);
    expect(b - r, greaterThan(60));
    expect(tester.takeException(), isNull);
  });

  Widget fallbackApp({Widget? child}) => MaterialApp(
    home: Scaffold(
      body: GlassBackdropScope(
        renderMode: GlassRenderMode.backdropFilter,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _CheckerboardPainter()),
            Center(
              child: LiquidGlassContainer(
                width: 200,
                height: 200,
                settings: const LiquidGlassSettings(
                  blurRadius: 20, // 40 device px at dpr 2
                  thickness: 30,
                ),
                child: child,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  testWidgets('backdropFilter mode renders BackdropFilter stack, never '
      'captures', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(fallbackApp(child: const Text('on glass')));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    final scope = _scope(tester);
    expect(scope.fallbackActive, isTrue);
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, 0);
    // one compose(magnify, blur) backdrop layer per pane
    expect(tester.layers.whereType<BackdropFilterLayer>().length, 1);
    // child paints on top of the fallback layers
    expect(find.text('on glass'), findsOneWidget);
  });

  testWidgets('fallback flag flips cleanly at runtime', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(fallbackApp());
    await tester.pump();
    expect(_scope(tester).hasBackdrop, isFalse);

    // full impl: capture resumes
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            renderMode: GlassRenderMode.capture,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                const Center(
                  child: LiquidGlassContainer(width: 200, height: 200),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final scope = _scope(tester);
    expect(scope.fallbackActive, isFalse);
    expect(scope.hasBackdrop, isTrue);
    expect(scope.generation, greaterThan(0));
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);

    // and back to fallback: capture resources released
    await tester.pumpWidget(fallbackApp());
    await tester.pump();
    expect(_scope(tester).fallbackActive, isTrue);
    expect(_scope(tester).hasBackdrop, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backdrop change inside a descendant RepaintBoundary '
      'recaptures', (tester) async {
    await _setUp(tester);
    var color = const Color(0xFFFFFFFF);
    late StateSetter setColor;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // backdrop isolated behind its own boundary: its repaints
                  // never mark the scope dirty
                  RepaintBoundary(
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        setColor = setState;
                        return ColoredBox(color: color);
                      },
                    ),
                  ),
                  const Positioned(
                    left: 100,
                    top: 100,
                    child: LiquidGlassContainer(width: 200, height: 200),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;

    setColor(() => color = const Color(0xFF000000));
    await tester.pump(); // boundary repaints; post-frame watcher detects
    await tester.pump(); // scope recaptures
    expect(scope.generation, greaterThan(genBefore));

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int lum(int x, int y) => data!.getUint8((y * image!.width + x) * 4);
    // the glass interior must refract the new black, not the stale white
    expect(lum(200, 200), lessThan(50));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling a list under glass recaptures', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              children: [
                // viewport and items are repaint boundaries
                ListView.builder(
                  itemExtent: 50,
                  itemCount: 100,
                  itemBuilder: (context, i) => ColoredBox(
                    color: i.isEven
                        ? const Color(0xFFFFFFFF)
                        : const Color(0xFF808080),
                  ),
                ),
                const Positioned(
                  left: 20,
                  top: 20,
                  child: LiquidGlassContainer(width: 150, height: 150),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;

    await tester.drag(find.byType(ListView), const Offset(0, -120));
    await tester.pump(); // viewport repainted; watcher detects
    await tester.pump(); // scope recaptures
    expect(scope.generation, greaterThan(genBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('composited opacity change under glass recaptures with the '
      'right alpha', (tester) async {
    await _setUp(tester);
    final controller = AnimationController(
      vsync: const TestVSync(),
      value: 0.5,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFFFFFF)),
                  // RenderAnimatedOpacity: a repaint boundary whose alpha
                  // lives in its composited layer, not in a picture
                  FadeTransition(
                    opacity: controller,
                    child: const ColoredBox(color: Color(0xFF000000)),
                  ),
                  const Positioned(
                    left: 100,
                    top: 100,
                    child: LiquidGlassContainer(width: 200, height: 200),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(); // settle the first-frame uncomposited recapture
    final scope = _scope(tester);
    final genBefore = scope.generation;

    controller.value = 0.9; // composited-layer update only, no repaint
    await tester.pump();
    await tester.pump();
    expect(scope.generation, greaterThan(genBefore));

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int lum(int x, int y) => data!.getUint8((y * image!.width + x) * 4);
    // 0.9 black over white ~= 25; a capture stuck at 0.5 would read ~127,
    // one ignoring opacity entirely ~0 is not distinguishable — the alpha
    // matters, so assert the refracted value tracks it
    expect(lum(200, 200), lessThan(60));
    expect(tester.takeException(), isNull);
  });

  testWidgets('dry layout and intrinsics match Container semantics', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                const Center(
                  child: LiquidGlassContainer(
                    padding: EdgeInsets.all(20),
                    child: SizedBox(width: 100, height: 50),
                  ),
                ),
                const Positioned(
                  left: 0,
                  top: 0,
                  child: LiquidGlassContainer(width: 300, height: 200),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final panes = tester
        .renderObjectList<RenderLiquidGlassContainer>(
          find.byType(LiquidGlassContainer),
        )
        .toList();
    final wrapping = panes[0];
    final fixed = panes[1];

    // dry layout mirrors performLayout
    const loose = BoxConstraints(maxWidth: 600, maxHeight: 600);
    expect(wrapping.getDryLayout(loose), const Size(140, 90));
    expect(wrapping.getDryLayout(loose), wrapping.size);
    expect(fixed.getDryLayout(loose), const Size(300, 200));

    // intrinsics: child + padding, or the explicit dimension
    expect(wrapping.getMinIntrinsicWidth(double.infinity), 140);
    expect(wrapping.getMaxIntrinsicWidth(double.infinity), 140);
    expect(wrapping.getMinIntrinsicHeight(double.infinity), 90);
    expect(wrapping.getMaxIntrinsicHeight(double.infinity), 90);
    expect(fixed.getMinIntrinsicWidth(double.infinity), 300);
    expect(fixed.getMaxIntrinsicHeight(double.infinity), 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pane participates in IntrinsicHeight and baseline rows', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                Center(
                  child: IntrinsicHeight(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        SizedBox(width: 40, height: 30),
                        LiquidGlassContainer(
                          padding: EdgeInsets.all(10),
                          child: SizedBox(width: 20, height: 60),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  bottom: 0,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Text('A', style: TextStyle(fontSize: 20)),
                      LiquidGlassContainer(
                        padding: EdgeInsets.all(12),
                        child: Text('B', style: TextStyle(fontSize: 20)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    // IntrinsicHeight sizes to the pane's intrinsic height (60 + 20 padding)
    expect(tester.getSize(find.byType(IntrinsicHeight)).height, 80);
    // baseline row: glass text's on-screen baseline matches its sibling's
    expect(
      tester.getTopLeft(find.text('B')).dy,
      tester.getTopLeft(find.text('A')).dy,
    );
  });

  testWidgets('animated blur radius keeps the blur texture cache bounded', (
    tester,
  ) async {
    await _setUp(tester);
    var radius = 5.0;
    late StateSetter setRadius;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFFFFFFFF)),
                Positioned(
                  left: 100,
                  top: 100,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      setRadius = setState;
                      return LiquidGlassContainer(
                        width: 200,
                        height: 200,
                        settings: LiquidGlassSettings(blurRadius: radius),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // static backdrop, changing radius: churn mode exits after the stable
    // stretch and the shared full-scope blur cache takes over
    for (var r = 5; r <= 60; r++) {
      setRadius(() => radius = r.toDouble());
      await tester.pump(const Duration(milliseconds: 16));
    }
    final scope = _scope(tester);
    expect(scope.isChurning, isFalse);
    expect(scope.debugBlurTextureCount, greaterThan(0));
    expect(scope.debugBlurTextureCount, lessThanOrEqualTo(8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('retained composited layers in a clean boundary stay on '
      'screen', (tester) async {
    await _setUp(tester);
    const invert = ColorFilter.matrix([
      -1, 0, 0, 0, 255, //
      0, -1, 0, 0, 255, //
      0, 0, -1, 0, 255, //
      0, 0, 0, 1, 0, //
    ]);
    var paneLeft = 400.0;
    late StateSetter setPaneLeft;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFFFFFF)),
                  // content that pushes retained composited layers, isolated
                  // behind its own boundary
                  Positioned(
                    left: 60,
                    top: 60,
                    width: 120,
                    height: 90,
                    child: RepaintBoundary(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const Positioned(
                            left: 0,
                            top: 0,
                            width: 120,
                            height: 40,
                            child: ColorFiltered(
                              colorFilter: invert,
                              child: ColoredBox(color: Color(0xFFFF0000)),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            top: 50,
                            width: 120,
                            height: 40,
                            child: ClipRect(
                              child: BackdropFilter(
                                filter: ui.ImageFilter.blur(
                                  sigmaX: 4,
                                  sigmaY: 4,
                                ),
                                child: const ColoredBox(
                                  color: Color(0x8800FF00),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  StatefulBuilder(
                    builder: (context, setState) {
                      setPaneLeft = setState;
                      return Positioned(
                        left: paneLeft,
                        top: 400,
                        child: const LiquidGlassContainer(
                          width: 150,
                          height: 150,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).first,
      );
      final image = await tester.runAsync(() => boundary.toImage());
      final data = await tester.runAsync(
        () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      int ch(int x, int y, int c) =>
          data!.getUint8((y * image!.width + x) * 4 + c);
      // sanity: the content is on screen before the clean-boundary reuse
      expect(ch(120, 80, 0), lessThan(60));
    }
    // scope repaints while the boundary is clean: the capture must not steal
    // the boundary's retained layers
    setPaneLeft(() => paneLeft = 410);
    await tester.pump();
    await tester.pump();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int ch(int x, int y, int c) =>
        data!.getUint8((y * image!.width + x) * 4 + c);
    // inverted red box must read cyan, not the white backdrop
    expect(ch(120, 80, 0), lessThan(60)); // r
    expect(ch(120, 80, 1), greaterThan(200)); // g
    // semi-green box over the backdrop filter must still be green-tinted
    expect(ch(120, 130, 1) - ch(120, 130, 0), greaterThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pane inside a clean boundary follows backdrop changes', (
    tester,
  ) async {
    await _setUp(tester);
    var color = const Color(0xFFFFFFFF);
    late StateSetter setColor;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  StatefulBuilder(
                    builder: (context, setState) {
                      setColor = setState;
                      return ColoredBox(color: color);
                    },
                  ),
                  const Positioned(
                    left: 100,
                    top: 100,
                    child: RepaintBoundary(
                      child: LiquidGlassContainer(width: 200, height: 200),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    setColor(() => color = const Color(0xFF000000));
    await tester.pump(); // scope recaptures, pane's boundary is clean
    await tester.pump(); // post-frame check marks the stale pane
    await tester.pump(); // pane repaints with the new texture

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int lum(int x, int y) => data!.getUint8((y * image!.width + x) * 4);
    // the glass interior must show the new black, not stale white
    expect(lum(200, 200), lessThan(50));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a follower is captured where its leader put it', (tester) async {
    await _setUp(tester);
    final link = LayerLink();
    var leaderAt = const Offset(100, 100);
    late StateSetter setLeaderAt;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFFFFFF)),
                  StatefulBuilder(
                    builder: (context, setState) {
                      setLeaderAt = setState;
                      return Positioned(
                        left: leaderAt.dx,
                        top: leaderAt.dy,
                        child: CompositedTransformTarget(
                          link: link,
                          child: const SizedBox(width: 200, height: 200),
                        ),
                      );
                    },
                  ),
                  // laid out far from the glass: only its leader brings it
                  // under the pane
                  Positioned(
                    left: 400,
                    top: 400,
                    child: CompositedTransformFollower(
                      link: link,
                      child: const ColoredBox(
                        color: Color(0xFF000000),
                        child: SizedBox(width: 200, height: 200),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 100,
                    top: 100,
                    child: RepaintBoundary(
                      child: LiquidGlassContainer(width: 200, height: 200),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }

    Future<int> lum(int x, int y) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).first,
      );
      final image = await tester.runAsync(() => boundary.toImage());
      final data = await tester.runAsync(
        () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      return data!.getUint8((y * image!.width + x) * 4);
    }

    expect(await lum(200, 200), lessThan(50));

    // a replayed follower is ordinary content: nothing changes, nothing is
    // recaptured
    final scope = _scope(tester);
    final genSettled = scope.generation;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scope.generation, genSettled);
    expect(tester.binding.hasScheduledFrame, isFalse);

    setLeaderAt(() => leaderAt = const Offset(350, 350));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(await lum(200, 200), greaterThan(200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('in-place path mutation invalidates the capture', (tester) async {
    await _setUp(tester);
    final path = Path()..addRect(const Rect.fromLTWH(100, 100, 100, 100));
    var rev = 0;
    late StateSetter repaint;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFFFFFFFF)),
                StatefulBuilder(
                  builder: (context, setState) {
                    repaint = setState;
                    return CustomPaint(painter: _PathPainter(path, rev));
                  },
                ),
                const Positioned(
                  left: 300,
                  top: 300,
                  child: LiquidGlassContainer(width: 150, height: 150),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;

    // same identity, same bounds, different geometry
    repaint(() {
      rev++;
      path
        ..reset()
        ..addOval(const Rect.fromLTWH(100, 100, 100, 100));
    });
    await tester.pump();
    await tester.pump();
    expect(scope.generation, greaterThan(genBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass moving over Material (fresh identical paths) reuses '
      'the capture', (tester) async {
    await _setUp(tester);
    var paneLeft = 350.0;
    late StateSetter setPaneLeft;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFFFFFFFF)),
                const Positioned(
                  left: 80,
                  top: 80,
                  child: Card(
                    elevation: 4,
                    child: SizedBox(width: 140, height: 90),
                  ),
                ),
                StatefulBuilder(
                  builder: (context, setState) {
                    setPaneLeft = setState;
                    return Positioned(
                      left: paneLeft,
                      top: 300,
                      child: const LiquidGlassContainer(
                        width: 150,
                        height: 150,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;

    for (var i = 1; i <= 5; i++) {
      setPaneLeft(() => paneLeft = 350.0 + i * 4);
      await tester.pump(const Duration(milliseconds: 16));
    }
    // PhysicalShape allocates a fresh (identical) path per paint: the
    // content hash must match, so the capture is reused
    expect(scope.generation, genBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scope resize with identical draw commands recaptures', (
    tester,
  ) async {
    await _setUp(tester);
    var side = 400.0;
    late StateSetter setSide;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                setSide = setState;
                return SizedBox(
                  width: side,
                  height: side,
                  child: GlassBackdropScope(
                    child: Stack(
                      fit: StackFit.expand,
                      children: const [
                        Positioned(
                          left: 0,
                          top: 0,
                          width: 100,
                          height: 100,
                          child: ColoredBox(color: Color(0xFFFFFFFF)),
                        ),
                        Positioned(
                          left: 20,
                          top: 20,
                          child: LiquidGlassContainer(width: 100, height: 100),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final scope = _scope(tester);
    final genBefore = scope.generation;
    setSide(() => side = 500);
    await tester.pump();
    await tester.pump();
    expect(scope.generation, greaterThan(genBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('nested panes assert in debug', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CheckerboardPainter()),
                const Center(
                  child: LiquidGlassContainer(
                    width: 300,
                    height: 300,
                    child: Center(
                      child: LiquidGlassContainer(width: 100, height: 100),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isAssertionError);
  });

  testWidgets('thickness 0 renders without artifacts', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: const [
                  ColoredBox(color: Color(0xFFFFFFFF)),
                  Positioned(
                    left: 100,
                    top: 100,
                    child: LiquidGlassContainer(
                      width: 200,
                      height: 200,
                      settings: LiquidGlassSettings(thickness: 0),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    int lum(int x, int y) => data!.getUint8((y * image!.width + x) * 4);
    // interior over white stays white; a NaN ring would corrupt the fringe
    expect(lum(200, 200), greaterThan(200));
    expect(lum(102, 200), greaterThan(150)); // just inside the left edge
    expect(tester.takeException(), isNull);
  });

  testWidgets('upper pane movement reuses the composite crop', (tester) async {
    await _setUp(tester);
    var upperLeft = 220.0;
    late StateSetter setUpperLeft;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFFFFFFFF)),
                const Positioned(
                  left: 100,
                  top: 100,
                  child: LiquidGlassContainer(width: 200, height: 200),
                ),
                StatefulBuilder(
                  builder: (context, setState) {
                    setUpperLeft = setState;
                    return Positioned(
                      left: upperLeft,
                      top: 140,
                      child: const LiquidGlassContainer(
                        width: 200,
                        height: 200,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    RenderLiquidGlassContainer.debugCropTextureBuilds = 0;
    for (var i = 1; i <= 5; i++) {
      setUpperLeft(() => upperLeft = 220.0 + i * 2);
      await tester.pump(const Duration(milliseconds: 16));
    }
    // the crop content (backdrop + lower pane) did not change: the upper
    // pane's own movement must not rebuild it (1 allowed for a grid cross)
    expect(
      RenderLiquidGlassContainer.debugCropTextureBuilds,
      lessThanOrEqualTo(1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('nested scopes assert in debug', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: GlassBackdropScope(child: GlassBackdropScope(child: Container())),
      ),
    );
    expect(tester.takeException(), isFlutterError);
  });

  testWidgets('scaled pane samples the backdrop where it is drawn', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _SplitPainter(150)),
                  // drawn over 100..200 x 100..200; the split runs through it
                  Positioned(
                    left: 100,
                    top: 100,
                    child: Transform.scale(
                      scale: 0.5,
                      alignment: Alignment.topLeft,
                      child: const LiquidGlassContainer(
                        width: 200,
                        height: 200,
                        settings: _clearGlass,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final snapshot = await _snapshot(tester);
    // clear glass shows the backdrop right beneath it: red left of the split,
    // blue right of it (unscaled sampling would read blue from x 180 at 140)
    expect(snapshot.red(140, 150), greaterThan(200));
    expect(snapshot.blue(140, 150), lessThan(50));
    expect(snapshot.red(160, 150), lessThan(50));
    expect(snapshot.blue(160, 150), greaterThan(200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scaled lower pane shows through an upper pane at its size', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFFFFFF)),
                  // red child drawn over 100..200 x 100..200
                  Positioned(
                    left: 100,
                    top: 100,
                    child: Transform.scale(
                      scale: 0.5,
                      alignment: Alignment.topLeft,
                      child: LiquidGlassContainer(
                        width: 200,
                        height: 200,
                        settings: _clearGlass,
                        child: Container(color: const Color(0xFFFF0000)),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 150,
                    top: 100,
                    child: LiquidGlassContainer(
                      width: 200,
                      height: 200,
                      settings: _clearGlass,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final snapshot = await _snapshot(tester);
    // through the upper pane: the scaled child where it is drawn ...
    expect(snapshot.red(175, 150), greaterThan(200));
    expect(snapshot.blue(175, 150), lessThan(50));
    // ... and white past it, where the child would reach unscaled
    expect(snapshot.red(250, 150), greaterThan(200));
    expect(snapshot.blue(250, 150), greaterThan(200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('downscaled blur spreads an edge by sigma = blurRadius / 3', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _SplitPainter(300)),
                  const Positioned(
                    left: 150,
                    top: 150,
                    child: LiquidGlassContainer(
                      width: 300,
                      height: 300,
                      // 40 device px at dpr 2: blurred at a quarter size
                      settings: LiquidGlassSettings(
                        thickness: 0,
                        blurRadius: 20,
                        tint: Color(0x00000000),
                        shadowIntensity: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final snapshot = await _snapshot(tester);
    // 10%..90% of the red-to-blue step across the split, in logical px; a
    // gaussian edge spans 2.56 sigma, 17 px at sigma 20 / 3 (a blur applied
    // at the quarter-size texel scale would span about 4)
    int? crossing(double fraction) {
      for (var x = 250; x < 350; x++) {
        if (snapshot.blue(x, 300) >= 255 * fraction) {
          return x;
        }
      }
      return null;
    }

    final from = crossing(0.1);
    final to = crossing(0.9);
    if (from == null || to == null) {
      fail('no red-to-blue step across the split');
    }
    expect(to - from, inInclusiveRange(13, 21));
    expect(tester.takeException(), isNull);
  });

  /// A lower pane with an opaque red child inside [wrap], overlapped by an
  /// upper pane on the right; both clear, over white.
  Widget layeredLowerPane(Widget Function(Widget pane) wrap) => MaterialApp(
    home: RepaintBoundary(
      child: Scaffold(
        body: GlassBackdropScope(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFFFFFFFF)),
              Positioned(
                left: 100,
                top: 100,
                child: wrap(
                  LiquidGlassContainer(
                    width: 200,
                    height: 200,
                    settings: _clearGlass,
                    child: Container(color: const Color(0xFFFF0000)),
                  ),
                ),
              ),
              const Positioned(
                left: 220,
                top: 140,
                child: LiquidGlassContainer(
                  width: 200,
                  height: 200,
                  settings: _clearGlass,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('a lower pane under an Opacity reads faded through an upper '
      'pane', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      layeredLowerPane((pane) {
        return Opacity(opacity: 0.2, child: pane);
      }),
    );
    await tester.pump();
    await tester.pump();
    final snapshot = await _snapshot(tester);
    // on screen, beside the upper pane: red at 0.2 over white
    expect(snapshot.blue(150, 250), inInclusiveRange(190, 215));
    // through the upper pane: the same faded red, not the opaque child
    expect(snapshot.red(280, 250), greaterThan(240));
    expect(snapshot.blue(280, 250), inInclusiveRange(190, 215));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lower pane under a ColorFiltered reads filtered through an '
      'upper pane', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      layeredLowerPane((pane) {
        return ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color(0xFF0000FF),
            BlendMode.srcIn,
          ),
          child: pane,
        );
      }),
    );
    await tester.pump();
    await tester.pump();
    final snapshot = await _snapshot(tester);
    // on screen, beside the upper pane: the red child filtered to blue
    expect(snapshot.red(150, 250), lessThan(20));
    expect(snapshot.blue(150, 250), greaterThan(235));
    // through the upper pane: the same blue, not the unfiltered red
    expect(snapshot.red(280, 250), lessThan(20));
    expect(snapshot.blue(280, 250), greaterThan(235));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an Opacity around both panes fades the lower pane once', (
    tester,
  ) async {
    await _setUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFFFFFF)),
                  Opacity(
                    opacity: 0.2,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 100,
                          top: 100,
                          child: LiquidGlassContainer(
                            width: 200,
                            height: 200,
                            settings: _clearGlass,
                            child: Container(color: const Color(0xFFFF0000)),
                          ),
                        ),
                        const Positioned(
                          left: 220,
                          top: 140,
                          child: LiquidGlassContainer(
                            width: 200,
                            height: 200,
                            settings: _clearGlass,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final snapshot = await _snapshot(tester);
    // the shared Opacity fades the upper pane's output as a whole: what it
    // samples of the lower pane is not faded again (0.04 red would read
    // nearly white)
    expect(snapshot.blue(150, 250), inInclusiveRange(190, 215));
    expect(snapshot.blue(280, 250), inInclusiveRange(190, 215));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lower pane in a clean boundary stays in the upper pane '
      'across scope repaints', (tester) async {
    await _setUp(tester);
    var color = const Color(0xFFFFFFFF);
    late StateSetter setColor;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  StatefulBuilder(
                    builder: (context, setState) {
                      setColor = setState;
                      return ColoredBox(color: color);
                    },
                  ),
                  // strongly tinted, childless: only its glass output can
                  // tint the upper pane
                  const Positioned(
                    left: 100,
                    top: 100,
                    child: RepaintBoundary(
                      child: LiquidGlassContainer(
                        width: 200,
                        height: 200,
                        settings: LiquidGlassSettings(
                          thickness: 0,
                          blurRadius: 0,
                          tint: Color(0xCCFF0000),
                          shadowIntensity: 0,
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 220,
                    top: 140,
                    child: LiquidGlassContainer(
                      width: 200,
                      height: 200,
                      settings: _clearGlass,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    var snapshot = await _snapshot(tester);
    expect(snapshot.red(280, 250) - snapshot.blue(280, 250), greaterThan(150));

    // the scope repaints and recaptures; the lower pane's boundary is clean
    setColor(() => color = const Color(0xFFEEEEEE));
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    snapshot = await _snapshot(tester);
    // through the upper pane: the lower pane's red body over the new grey
    expect(snapshot.red(280, 250) - snapshot.blue(280, 250), greaterThan(150));
    // the upper pane's interior past the lower pane shows the new grey
    expect(snapshot.red(390, 250), inInclusiveRange(228, 248));
    expect(snapshot.blue(390, 250), inInclusiveRange(228, 248));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an upper pane arriving over a pane in a clean boundary shows '
      'it', (tester) async {
    await _setUp(tester);
    var showUpper = false;
    late StateSetter setShowUpper;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: StatefulBuilder(
                builder: (context, setState) {
                  setShowUpper = setState;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0xFFFFFFFF)),
                      // childless and strongly tinted, as above
                      const Positioned(
                        left: 100,
                        top: 100,
                        child: RepaintBoundary(
                          child: LiquidGlassContainer(
                            width: 200,
                            height: 200,
                            settings: LiquidGlassSettings(
                              thickness: 0,
                              blurRadius: 0,
                              tint: Color(0xCCFF0000),
                              shadowIntensity: 0,
                            ),
                          ),
                        ),
                      ),
                      if (showUpper)
                        const Positioned(
                          left: 220,
                          top: 140,
                          child: LiquidGlassContainer(
                            width: 200,
                            height: 200,
                            settings: _clearGlass,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // nothing sampled the lower pane, so it recorded no output; the scope
    // repaints for the new pane while the lower pane's boundary stays clean
    setShowUpper(() => showUpper = true);
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    final snapshot = await _snapshot(tester);
    expect(snapshot.red(280, 250) - snapshot.blue(280, 250), greaterThan(150));
    // converged: no repaint keeps scheduling frames
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  /// A pane with refraction and a 20 px blur (40 device px at dpr 2, sigma
  /// 6.7 px) and nothing else: no dispersion, fresnel, glare, tint or
  /// shadow. A rect outline keeps the normal along the top edge vertical, so
  /// the rim samples the backdrop column it sits over.
  LiquidGlassContainer blurEdgePane({required bool blurEdge}) {
    return LiquidGlassContainer(
      width: 200,
      height: 200,
      settings: LiquidGlassSettings(
        shape: const GlassShape.rect(),
        dispersion: 0,
        fresnelIntensity: 0,
        glareIntensity: 0,
        blurRadius: 20,
        blurEdge: blurEdge,
        tint: const Color(0x00000000),
        shadowIntensity: 0,
      ),
    );
  }

  /// Over a red | blue split at x = 300: [sharpPane] (the blurEdge-off pane,
  /// top 40) and a blurEdge pane at left 200, top 320. Both straddle the
  /// split, and they sit too far apart for either to sample the other.
  Widget blurEdgeScene(Widget sharpPane) {
    return MaterialApp(
      home: RepaintBoundary(
        child: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _SplitPainter(300)),
                sharpPane,
                Positioned(
                  left: 200,
                  top: 320,
                  child: blurEdgePane(blurEdge: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The rims at x = 302, 2.5 px right of the split (pixel centres) and
  /// 2.5 px inside each pane's top edge, where the backdrop is pure blue and
  /// blurred about 35% red (a gaussian edge at sigma 6.7 px).
  void expectBlurEdgeRims(_Snapshot snapshot) {
    // blurEdge off: the rim mixes the blur in by depth (0.125 here), so
    // it shows the sharp backdrop
    expect(snapshot.red(302, 42), lessThan(40));
    expect(snapshot.blue(302, 42), greaterThan(215));
    // blurEdge on: the rim shows the blurred backdrop, sampled where it sits
    expect(snapshot.red(302, 322), inInclusiveRange(60, 140));
  }

  testWidgets('blurEdge picks the sharp or the blurred backdrop for the '
      'refraction rim on crop textures', (tester) async {
    await _setUp(tester);
    await tester.pumpWidget(
      blurEdgeScene(
        Positioned(left: 200, top: 40, child: blurEdgePane(blurEdge: false)),
      ),
    );
    await tester.pump();
    await tester.pump();
    // the first capture churns: each pane rasterizes its own crop
    expect(_scope(tester).isChurning, isTrue);
    expectBlurEdgeRims(await _snapshot(tester));
    expect(tester.takeException(), isNull);
  });

  testWidgets('blurEdge picks the sharp or the blurred backdrop for the '
      'refraction rim on the shared full-scope textures', (tester) async {
    await _setUp(tester);
    var sharpLeft = 200.0;
    late StateSetter setSharpLeft;
    await tester.pumpWidget(
      blurEdgeScene(
        StatefulBuilder(
          builder: (context, setState) {
            setSharpLeft = setState;
            return Positioned(
              left: sharpLeft,
              top: 40,
              child: blurEdgePane(blurEdge: false),
            );
          },
        ),
      ),
    );
    await tester.pump();
    // stable repaints (the sharp pane nudged and back) settle the scope
    // onto the shared full-scope textures
    for (var frame = 0; frame < 40; frame++) {
      setSharpLeft(() {
        sharpLeft = frame.isEven ? 201 : 200;
      });
      await tester.pump();
    }
    expect(_scope(tester).isChurning, isFalse);
    expectBlurEdgeRims(await _snapshot(tester));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty scope skips backdrop capture across initial paint and '
      'child repaints', (tester) async {
    await _setUp(tester);
    var phase = 0.0;
    var boundaryColor = const Color(0xFFFFFFFF);
    late StateSetter setPhase;
    late StateSetter setBoundaryColor;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                StatefulBuilder(
                  builder: (context, setState) {
                    setPhase = setState;
                    return CustomPaint(painter: _CheckerboardPainter(phase));
                  },
                ),
                Positioned(
                  left: 20,
                  top: 20,
                  width: 100,
                  height: 100,
                  child: RepaintBoundary(
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        setBoundaryColor = setState;
                        return ColoredBox(color: boundaryColor);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final scope = _scope(tester);
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, 0);
    expect(scope.isChurning, isFalse);
    expect(scope.debugBlurTextureCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    setPhase(() => phase = 20);
    await tester.pump();
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    setBoundaryColor(() => boundaryColor = const Color(0xFF000000));
    await tester.pump();
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mounting a glass container dynamically triggers capture and '
      'paints glass', (tester) async {
    await _setUp(tester);
    var showGlass = false;
    late StateSetter setShowGlass;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: StatefulBuilder(
                builder: (context, setState) {
                  setShowGlass = setState;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0xFFFF0000)),
                      if (showGlass)
                        const Positioned(
                          left: 100,
                          top: 100,
                          child: LiquidGlassContainer(
                            width: 200,
                            height: 200,
                            settings: LiquidGlassSettings(
                              thickness: 0,
                              blurRadius: 0,
                              tint: Color(0x800000FF),
                              shadowIntensity: 0,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final scope = _scope(tester);
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, 0);

    setShowGlass(() => showGlass = true);
    await tester.pump();
    expect(scope.hasBackdrop, isTrue);
    expect(scope.generation, greaterThan(0));
    final snapshot = await _snapshot(tester);
    expect(snapshot.red(200, 200), greaterThan(100));
    expect(snapshot.blue(200, 200), greaterThan(100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mounting a glass container inside a RepaintBoundary triggers '
      'scope capture', (tester) async {
    await _setUp(tester);
    var showGlass = false;
    late StateSetter setShowGlass;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: Scaffold(
            body: GlassBackdropScope(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFF0000)),
                  Positioned(
                    left: 100,
                    top: 100,
                    width: 200,
                    height: 200,
                    child: RepaintBoundary(
                      child: StatefulBuilder(
                        builder: (context, setState) {
                          setShowGlass = setState;
                          return showGlass
                              ? const LiquidGlassContainer(
                                  width: 200,
                                  height: 200,
                                  settings: LiquidGlassSettings(
                                    thickness: 0,
                                    blurRadius: 0,
                                    tint: Color(0x800000FF),
                                    shadowIntensity: 0,
                                  ),
                                )
                              : const SizedBox.shrink();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final scope = _scope(tester);
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, 0);

    setShowGlass(() => showGlass = true);
    await tester.pump();
    expect(scope.hasBackdrop, isTrue);
    final gen = scope.generation;
    expect(gen, greaterThan(0));
    // Deeper boundary painted before the scope on frame 1; the stale-pane
    // pass repaints the pane on frame 2, and frame 3 settles the watcher.
    await tester.pump();
    final snapshot = await _snapshot(tester);
    expect(snapshot.red(200, 200), greaterThan(100));
    expect(snapshot.blue(200, 200), greaterThan(100));
    await tester.pump();
    expect(scope.generation, gen);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unmounting the last glass container drops capture and '
      'subsequent repaints stay uncaptured', (tester) async {
    await _setUp(tester);
    var phase = 0.0;
    var boundaryColor = const Color(0xFFFFFFFF);
    var showFirst = true;
    var showSecond = true;
    var firstLeft = 100.0;
    late StateSetter setPhase;
    late StateSetter setBoundaryColor;
    late StateSetter setFirst;
    late StateSetter setSecond;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassBackdropScope(
            child: Stack(
              fit: StackFit.expand,
              children: [
                StatefulBuilder(
                  builder: (context, setState) {
                    setPhase = setState;
                    return CustomPaint(painter: _CheckerboardPainter(phase));
                  },
                ),
                Positioned(
                  left: 20,
                  top: 20,
                  width: 80,
                  height: 80,
                  child: RepaintBoundary(
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        setBoundaryColor = setState;
                        return ColoredBox(color: boundaryColor);
                      },
                    ),
                  ),
                ),
                StatefulBuilder(
                  builder: (context, setState) {
                    setFirst = setState;
                    return showFirst
                        ? Positioned(
                            left: firstLeft,
                            top: 40,
                            child: const LiquidGlassContainer(
                              width: 120,
                              height: 120,
                              settings: LiquidGlassSettings(blurRadius: 12),
                            ),
                          )
                        : const SizedBox.shrink();
                  },
                ),
                Positioned(
                  left: 260,
                  top: 260,
                  width: 120,
                  height: 120,
                  child: RepaintBoundary(
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        setSecond = setState;
                        return showSecond
                            ? const LiquidGlassContainer(
                                width: 120,
                                height: 120,
                                settings: LiquidGlassSettings(blurRadius: 12),
                              )
                            : const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // Settle onto shared full-scope textures so blur textures are populated.
    for (var frame = 0; frame < 35; frame++) {
      setFirst(() => firstLeft = frame.isEven ? 101 : 100);
      await tester.pump();
    }
    final scope = _scope(tester);
    expect(scope.hasBackdrop, isTrue);
    expect(scope.isChurning, isFalse);
    expect(scope.debugBlurTextureCount, greaterThan(0));

    // 2 -> 1 keeps capture alive.
    setFirst(() => showFirst = false);
    await tester.pump();
    expect(scope.hasBackdrop, isTrue);

    // 1 -> 0 inside an isolated RepaintBoundary releases capture immediately.
    setSecond(() => showSecond = false);
    await tester.pump();
    expect(scope.hasBackdrop, isFalse);
    expect(scope.isChurning, isFalse);
    expect(scope.debugBlurTextureCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    final genAfterUnmount = scope.generation;

    // Subsequent direct and boundary repaints remain uncaptured.
    setPhase(() => phase = 20);
    await tester.pump();
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, genAfterUnmount);
    expect(tester.binding.hasScheduledFrame, isFalse);

    setBoundaryColor(() => boundaryColor = const Color(0xFF00FF00));
    await tester.pump();
    expect(scope.hasBackdrop, isFalse);
    expect(scope.generation, genAfterUnmount);
    expect(tester.binding.hasScheduledFrame, isFalse);

    // 0 -> 1 again recaptures cleanly with a fresh generation.
    setFirst(() => showFirst = true);
    await tester.pump();
    expect(scope.hasBackdrop, isTrue);
    expect(scope.generation, greaterThan(genAfterUnmount));
    expect(tester.takeException(), isNull);
  });
}
