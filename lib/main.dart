import 'dart:async';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  runApp(const MirrorApp());
}

class MirrorApp extends StatelessWidget {
  const MirrorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'آینه',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.black,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFB7A7FF),
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: const MirrorScreen(),
      );
}

class MirrorScreen extends StatefulWidget {
  const MirrorScreen({super.key});

  @override
  State<MirrorScreen> createState() => _MirrorScreenState();
}

class _MirrorScreenState extends State<MirrorScreen> with WidgetsBindingObserver {
  static const double _minimumScale = 0.5;
  static const double _maximumScale = 1.5;
  static const String _widthKey = 'mirror_width_scale';
  static const String _heightKey = 'mirror_height_scale';

  CameraController? _controller;
  bool _isInitializing = false;
  bool _showControls = true;
  String? _cameraError;
  double _widthScale = 1;
  double _heightScale = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreSettings());
    unawaited(_initializeCamera());
  }

  Future<void> _restoreSettings() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _widthScale = (preferences.getDouble(_widthKey) ?? 1)
            .clamp(_minimumScale, _maximumScale).toDouble();
        _heightScale = (preferences.getDouble(_heightKey) ?? 1)
            .clamp(_minimumScale, _maximumScale).toDouble();
      });
    } catch (_) {
      // The mirror remains usable if local preferences are unavailable.
    }
  }

  Future<void> _saveSettings() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setDouble(_widthKey, _widthScale);
      await preferences.setDouble(_heightKey, _heightScale);
    } catch (_) {
      // Saving is best-effort and must not interrupt the preview.
    }
  }

  Future<void> _initializeCamera() async {
    if (_isInitializing || !mounted) return;
    _isInitializing = true;
    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', 'هیچ دوربینی پیدا نشد.');
      }

      final frontCameras = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.front,
      );
      final selectedCamera = frontCameras.isNotEmpty ? frontCameras.first : cameras.first;
      final cameraController = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        enableAudio: false,
      );
      _controller = cameraController;
      await cameraController.initialize();

      if (!mounted) {
        await cameraController.dispose();
        return;
      }
      setState(() => _cameraError = null);
    } on CameraException catch (error) {
      if (!mounted) return;
      setState(() {
        _cameraError = switch (error.code) {
          'CameraAccessDenied' => 'اجازه دسترسی به دوربین داده نشده است.',
          'CameraAccessDeniedWithoutPrompt' => 'دسترسی دوربین را از تنظیمات گوشی فعال کن.',
          'CameraAccessRestricted' => 'دسترسی به دوربین محدود شده است.',
          _ => error.description ?? 'راه‌اندازی دوربین ناموفق بود.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _cameraError = 'راه‌اندازی دوربین ناموفق بود.');
    } finally {
      _isInitializing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      final oldController = _controller;
      _controller = null;
      if (oldController != null) unawaited(oldController.dispose());
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_initializeCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  void _resetScale() {
    setState(() {
      _widthScale = 1;
      _heightScale = 1;
    });
    unawaited(_saveSettings());
  }

  String _percentage(double value) => '${(value * 100).round()}٪';

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final isCameraReady = controller != null && controller.value.isInitialized;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Colors.black,
            child: isCameraReady
                ? ClipRect(
                    child: Transform.scale(
                      scaleX: _widthScale,
                      scaleY: _heightScale,
                      child: SizedBox.expand(child: CameraPreview(controller)),
                    ),
                  )
                : _buildCameraStatus(),
          ),
          if (_showControls) ...[
            Positioned(
              top: MediaQuery.paddingOf(context).top + 14,
              right: 16,
              child: _roundButton(
                icon: Icons.visibility_off_rounded,
                tooltip: 'مخفی کردن تنظیمات',
                onPressed: () => setState(() => _showControls = false),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 18,
              child: _buildControls(),
            ),
          ] else
            Positioned(
              top: MediaQuery.paddingOf(context).top + 14,
              right: 16,
              child: _roundButton(
                icon: Icons.tune_rounded,
                tooltip: 'نمایش تنظیمات',
                onPressed: () => setState(() => _showControls = true),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCameraStatus() => Center(
        child: _cameraError == null
            ? const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  SizedBox(height: 18),
                  Text('در حال آماده‌سازی آینه...', style: TextStyle(color: Colors.white70, fontSize: 14)),
                ],
              )
            : Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 42),
                    const SizedBox(height: 16),
                    Text(_cameraError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () => unawaited(_initializeCamera()),
                      icon: const Icon(Icons.refresh),
                      label: const Text('تلاش دوباره'),
                    ),
                  ],
                ),
              ),
      );

  Widget _buildControls() => Directionality(
        textDirection: TextDirection.rtl,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xE61A1A1A),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.tune_rounded, color: Color(0xFFB7A7FF)),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text('تنظیم اندازه تصویر', style: TextStyle(
                        color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600,
                      )),
                    ),
                    TextButton(onPressed: _resetScale, child: const Text('بازنشانی')),
                  ],
                ),
                _buildSliderRow(
                  title: 'عرض تصویر',
                  value: _widthScale,
                  icon: Icons.width_normal_rounded,
                  onChanged: (value) => setState(() => _widthScale = value),
                ),
                _buildSliderRow(
                  title: 'ارتفاع تصویر',
                  value: _heightScale,
                  icon: Icons.height_rounded,
                  onChanged: (value) => setState(() => _heightScale = value),
                ),
                const SizedBox(height: 2),
                Text(
                  'برای دیدن آینه، تنظیمات را از بالای صفحه مخفی کن',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildSliderRow({
    required String title,
    required double value,
    required IconData icon,
    required ValueChanged<double> onChanged,
  }) =>
      Row(
        children: [
          Icon(icon, color: Colors.white60, size: 19),
          const SizedBox(width: 8),
          SizedBox(
            width: 76,
            child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ),
          Expanded(
            child: Slider(
              min: _minimumScale,
              max: _maximumScale,
              divisions: 100,
              value: value,
              onChanged: onChanged,
              onChangeEnd: (_) => unawaited(_saveSettings()),
            ),
          ),
          SizedBox(
            width: 42,
            child: Text(
              _percentage(value),
              textAlign: TextAlign.end,
              style: const TextStyle(color: Color(0xFFB7A7FF), fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );

  Widget _roundButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) =>
      Material(
        color: const Color(0xB31A1A1A),
        shape: const CircleBorder(),
        child: IconButton(onPressed: onPressed, tooltip: tooltip, color: Colors.white, icon: Icon(icon)),
      );
}
