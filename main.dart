import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const DriveDeckApp());
}

class DriveDeckApp extends StatelessWidget {
  const DriveDeckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Drive Deck Controller',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E0F11),
      ),
      home: const DashboardControllerScreen(),
    );
  }
}

class DashboardControllerScreen extends StatefulWidget {
  const DashboardControllerScreen({super.key});

  @override
  State<DashboardControllerScreen> createState() =>
      _DashboardControllerScreenState();
}

class _DashboardControllerScreenState extends State<DashboardControllerScreen> {
  // إعدادات الواجهة والإضاءة القابلة للتعديل
  Color _accentColor = const Color(0xFFFF9800);
  double _glowIntensity = 0.85;
  double _steeringSensitivity = 1.0;
  bool _swapPedals = false;
  bool _showRadioPanel = true;
  bool _showCameraJoystick = true;

  // حالة التحكم
  double _steerAngle = 0.0;
  double _gasValue = 0.0;
  double _brakeValue = 0.0;
  String _gear = 'D';
  bool _leftSignal = false;
  bool _rightSignal = false;
  bool _hazardLight = false;
  bool _headlights = false;
  bool _wipers = false;
  bool _cameraMode = false;
  bool _trailerToggle = false;
  bool _interiorToggle = false;
  int _radioStation = 1;
  Offset _lookStick = Offset.zero;

  // حالة البلوتوث
  BluetoothConnection? _btConnection;
  bool _isConnecting = false;
  String _connectionStatus = 'غير متصل';
  Timer? _streamTimer;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
    _streamTimer = Timer.periodic(const Duration(milliseconds: 35), (_) {
      _sendAnalogState();
    });
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    _btConnection?.dispose();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.locationWhenInUse,
    ].request();
  }

  Future<void> _openBluetoothDevicesDialog() async {
    await _requestPermissions();
    List<BluetoothDevice> bondedDevices = [];
    try {
      bondedDevices = await FlutterBluetoothSerial.instance.getBondedDevices();
    } catch (_) {}

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF181A1F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'اتصال البلوتوث باللابتوب',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (_btConnection != null && _btConnection!.isConnected)
                    TextButton.icon(
                      onPressed: () {
                        _btConnection?.finish();
                        setState(() {
                          _btConnection = null;
                          _connectionStatus = 'تم قطع الاتصال';
                        });
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.link_off, color: Colors.redAccent),
                      label: const Text(
                        'قطع الاتصال',
                        style: TextStyle(color: Colors.redAccent),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'اختر جهاز اللابتوب المقترن مسبقاً عبر البلوتوث:',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (bondedDevices.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'لا توجد أجهزة مقترنة. قم بإقران الموبايل واللابتوب من إعدادات البلوتوث أولاً.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: bondedDevices.length,
                    itemBuilder: (_, i) {
                      final device = bondedDevices[i];
                      return ListTile(
                        leading: Icon(Icons.laptop_windows, color: _accentColor),
                        title: Text(device.name ?? 'جهاز غير معروف'),
                        subtitle: Text(device.address),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.pop(ctx);
                          _connectToDevice(device);
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _connectToDevice(BluetoothDevice device) async {
    setState(() {
      _isConnecting = true;
      _connectionStatus = 'جاري الاتصال بـ ${device.name ?? device.address}...';
    });

    try {
      final connection = await BluetoothConnection.toAddress(device.address);
      setState(() {
        _btConnection = connection;
        _isConnecting = false;
        _connectionStatus = 'متصل: ${device.name ?? device.address}';
      });

      connection.input?.listen((_) {}, onDone: () {
        if (mounted) {
          setState(() {
            _btConnection = null;
            _connectionStatus = 'انقطع الاتصال';
          });
        }
      });
    } catch (e) {
      setState(() {
        _isConnecting = false;
        _connectionStatus = 'فشل الاتصال: تأكد من تشغيل سكربت اللابتوب';
      });
    }
  }

  void _sendPacket(Map<String, dynamic> payload) {
    final conn = _btConnection;
    if (conn == null || !conn.isConnected) return;
    try {
      final line = '${jsonEncode(payload)}\n';
      conn.output.add(Uint8List.fromList(utf8.encode(line)));
    } catch (_) {}
  }

  void _sendAnalogState() {
    if (_btConnection == null || !_btConnection!.isConnected) return;
    _sendPacket({
      'type': 'analog',
      'steer': double.parse(
        (_steerAngle * _steeringSensitivity).clamp(-1.0, 1.0).toStringAsFixed(3),
      ),
      'gas': double.parse(_gasValue.toStringAsFixed(3)),
      'brake': double.parse(_brakeValue.toStringAsFixed(3)),
      'lookX': double.parse(_lookStick.dx.toStringAsFixed(3)),
      'lookY': double.parse(_lookStick.dy.toStringAsFixed(3)),
    });
  }

  void _sendAction(String action, {dynamic value}) {
    HapticFeedback.selectionClick();
    _sendPacket({
      'type': 'action',
      'action': action,
      'value': value,
    });
  }

  void _openCustomizationSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF17191E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final palette = <Color>[
          const Color(0xFFFF9800),
          const Color(0xFF00E5FF),
          const Color(0xFFFF1744),
          const Color(0xFF00E676),
          const Color(0xFFE040FB),
          const Color(0xFFFFEB3B),
        ];

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(18),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'تخصيص الواجهة والإضاءة والتحكم',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 14),
                    const Text('لون الإضاءة الداخلية للوحة:',
                        style: TextStyle(color: Colors.white70)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      children: palette.map((c) {
                        final selected = c.value == _accentColor.value;
                        return GestureDetector(
                          onTap: () {
                            setState(() => _accentColor = c);
                            setModalState(() {});
                          },
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? Colors.white : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'شدة توهج الإضاءة: ${(_glowIntensity * 100).round()}%',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    Slider(
                      value: _glowIntensity,
                      min: 0.2,
                      max: 1.0,
                      activeColor: _accentColor,
                      onChanged: (v) {
                        setState(() => _glowIntensity = v);
                        setModalState(() {});
                      },
                    ),
                    Text(
                      'حساسية المقود: ${_steeringSensitivity.toStringAsFixed(1)}x',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    Slider(
                      value: _steeringSensitivity,
                      min: 0.5,
                      max: 1.5,
                      activeColor: _accentColor,
                      onChanged: (v) {
                        setState(() => _steeringSensitivity = v);
                        setModalState(() {});
                      },
                    ),
                    SwitchListTile(
                      activeColor: _accentColor,
                      title: const Text('عكس مكان دواسة البنزين والفرامل'),
                      value: _swapPedals,
                      onChanged: (v) {
                        setState(() => _swapPedals = v);
                        setModalState(() {});
                      },
                    ),
                    SwitchListTile(
                      activeColor: _accentColor,
                      title: const Text('إظهار شاشة الراديو / المسجل'),
                      value: _showRadioPanel,
                      onChanged: (v) {
                        setState(() => _showRadioPanel = v);
                        setModalState(() {});
                      },
                    ),
                    SwitchListTile(
                      activeColor: _accentColor,
                      title: const Text('إظهار جويستيك الكاميرا والنظر'),
                      value: _showCameraJoystick,
                      onChanged: (v) {
                        setState(() => _showCameraJoystick = v);
                        setModalState(() {});
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Color get _litColor => _accentColor.withOpacity(_glowIntensity.clamp(0.2, 1.0));

  @override
  Widget build(BuildContext context) {
    final isConnected = _btConnection != null && _btConnection!.isConnected;

    return Scaffold(
      backgroundColor: const Color(0xFF101215),
      body: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.center,
              radius: 1.1,
              colors: [
                Color(0xFF191C22),
                Color(0xFF0B0C0E),
              ],
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            children: [
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _openBluetoothDevicesDialog,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1D24),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isConnected
                                ? Colors.greenAccent.withOpacity(0.7)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isConnected
                                  ? Icons.bluetooth_connected
                                  : Icons.bluetooth_disabled,
                              size: 15,
                              color: isConnected
                                  ? Colors.greenAccent
                                  : Colors.white60,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _isConnecting ? 'جاري الاتصال...' : _connectionStatus,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: _openCustomizationSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1D24),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _litColor.withOpacity(0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tune, size: 15, color: _litColor),
                            const SizedBox(width: 5),
                            const Text(
                              'الإضاءة والواجهة',
                              style: TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      flex: 34,
                      child: _buildLeftSteeringSection(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 38,
                      child: _buildCenterDashboardSection(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 28,
                      child: _buildRightPedalsAndGearSection(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftSteeringSection() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildSignalButton(
              icon: Icons.arrow_back,
              active: _leftSignal || _hazardLight,
              onTap: () {
                setState(() => _leftSignal = !_leftSignal);
                _sendAction('turn_left', value: _leftSignal);
              },
            ),
            _buildSignalButton(
              icon: Icons.arrow_forward,
              active: _rightSignal || _hazardLight,
              onTap: () {
                setState(() => _rightSignal = !_rightSignal);
                _sendAction('turn_right', value: _rightSignal);
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Row(
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildSideRocker(
                    label: '-',
                    onTap: () => _sendAction('cruise_minus'),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size =
                        math.min(constraints.maxWidth, constraints.maxHeight);
                    return Center(
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          final center = Offset(size / 2, size / 2);
                          final delta = details.localPosition - center;
                          final angle = math.atan2(delta.dy, delta.dx);
                          final normalized =
                              (math.sin(angle - math.pi / 2)).clamp(-1.0, 1.0);
                          setState(() => _steerAngle = -normalized);
                        },
                        onPanEnd: (_) {
                          setState(() => _steerAngle = 0.0);
                        },
                        child: Transform.rotate(
                          angle: _steerAngle * (math.pi * 0.65),
                          child: SizedBox(
                            width: size,
                            height: size,
                            child: CustomPaint(
                              painter: _SteeringWheelPainter(
                                accentColor: _litColor,
                              ),
                              child: Center(
                                child: GestureDetector(
                                  onTapDown: (_) => _sendAction('horn_down'),
                                  onTapUp: (_) => _sendAction('horn_up'),
                                  child: Container(
                                    width: size * 0.22,
                                    height: size * 0.22,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1A1D22),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white24,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.campaign,
                                      color: Colors.white70,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 6),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildSideRocker(
                    label: '+',
                    onTap: () => _sendAction('cruise_plus'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCenterDashboardSection() {
    return Column(
      children: [
        Expanded(
          flex: 52,
          child: Row(
            children: [
              _buildVerticalToggle(
                onUp: () => _sendAction('window_left_up'),
                onDown: () => _sendAction('window_left_down'),
              ),
              const SizedBox(width: 6),
              _buildVerticalToggle(
                onUp: () => _sendAction('window_right_up'),
                onDown: () => _sendAction('window_right_down'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildRoundFuncButton(
                          icon: Icons.light_mode,
                          active: _headlights,
                          onTap: () {
                            setState(() => _headlights = !_headlights);
                            _sendAction('headlights', value: _headlights);
                          },
                        ),
                        _buildRoundFuncButton(
                          icon: Icons.speed,
                          active: _wipers,
                          onTap: () {
                            setState(() => _wipers = !_wipers);
                            _sendAction('wipers', value: _wipers);
                          },
                        ),
                        _buildRoundFuncButton(
                          icon: Icons.videocam,
                          active: _cameraMode,
                          onTap: () {
                            setState(() => _cameraMode = !_cameraMode);
                            _sendAction('camera_view');
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildPillToggle(
                          label: 'Trailer',
                          active: _trailerToggle,
                          onTap: () {
                            setState(() => _trailerToggle = !_trailerToggle);
                            _sendAction('trailer_attach');
                          },
                        ),
                        _buildPillToggle(
                          label: 'Interior',
                          active: _interiorToggle,
                          onTap: () {
                            setState(() => _interiorToggle = !_interiorToggle);
                            _sendAction('interior_light');
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: () => _sendAction('engine_start'),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF17191E),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: const Icon(Icons.power_settings_new,
                      size: 16, color: Colors.white70),
                ),
              ),
              const SizedBox(width: 18),
              GestureDetector(
                onTap: () {
                  setState(() => _hazardLight = !_hazardLight);
                  _sendAction('hazard', value: _hazardLight);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 58,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _hazardLight
                        ? _litColor.withOpacity(0.25)
                        : const Color(0xFF181A1F),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _hazardLight ? _litColor : Colors.white24,
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    color: _hazardLight ? _litColor : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (_showRadioPanel)
          Expanded(
            flex: 42,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF14161A),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _radioStation =
                            _radioStation > 1 ? _radioStation - 1 : 9;
                      });
                      _sendAction('media_prev');
                    },
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF1C1F26),
                        border: Border.all(color: _litColor, width: 1.5),
                      ),
                      child: Icon(Icons.skip_previous,
                          size: 16, color: _litColor),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: _litColor.withOpacity(0.88),
                        borderRadius: BorderRadius.circular(5),
                        boxShadow: [
                          BoxShadow(
                            color: _litColor.withOpacity(0.35),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          'CH-$_radioStation  |  FM 98.5',
                          style: const TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _radioStation =
                            _radioStation < 9 ? _radioStation + 1 : 1;
                      });
                      _sendAction('media_next');
                    },
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF1C1F26),
                        border: Border.all(color: _litColor, width: 1.5),
                      ),
                      child:
                          Icon(Icons.skip_next, size: 16, color: _litColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRightPedalsAndGearSection() {
    final brakePedal = _buildPedal(
      label: 'BRAKE',
      value: _brakeValue,
      topAccent: Colors.redAccent,
      onChanged: (v) => setState(() => _brakeValue = v),
    );
    final gasPedal = _buildPedal(
      label: 'GAS',
      value: _gasValue,
      topAccent: const Color(0xFF00E5FF),
      onChanged: (v) => setState(() => _gasValue = v),
    );

    return Column(
      children: [
        if (_showCameraJoystick)
          SizedBox(
            height: 76,
            child: Center(
              child: GestureDetector(
                onPanUpdate: (details) {
                  const radius = 26.0;
                  final dx = (details.localPosition.dx - 38) / radius;
                  final dy = (details.localPosition.dy - 38) / radius;
                  setState(() {
                    _lookStick = Offset(dx.clamp(-1.0, 1.0), dy.clamp(-1.0, 1.0));
                  });
                },
                onPanEnd: (_) => setState(() => _lookStick = Offset.zero),
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF16181D),
                    border: Border.all(color: Colors.white24, width: 1.5),
                  ),
                  child: Center(
                    child: Transform.translate(
                      offset: Offset(_lookStick.dx * 16, _lookStick.dy * 16),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF232730),
                          border: Border.all(color: _litColor, width: 1.2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14161A),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: ['P', 'R', 'N', 'D'].map((g) {
                      final active = _gear == g;
                      return GestureDetector(
                        onTap: () {
                          setState(() => _gear = g);
                          _sendAction('gear', value: g);
                        },
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: active
                                ? _litColor.withOpacity(0.22)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: active ? _litColor : Colors.white12,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              g,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: active ? _litColor : Colors.white60,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(child: _swapPedals ? gasPedal : brakePedal),
              const SizedBox(width: 6),
              Expanded(child: _swapPedals ? brakePedal : gasPedal),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPedal({
    required String label,
    required double value,
    required Color topAccent,
    required ValueChanged<double> onChanged,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        void updateFromY(double localY) {
          final v = (localY / math.max(h, 1)).clamp(0.0, 1.0);
          onChanged(v);
        }

        return GestureDetector(
          onPanStart: (d) => updateFromY(d.localPosition.dy),
          onPanUpdate: (d) => updateFromY(d.localPosition.dy),
          onPanEnd: (_) => onChanged(0.0),
          onTapDown: (d) => updateFromY(d.localPosition.dy),
          onTapUp: (_) => onChanged(0.0),
          child: Container(
            decoration: BoxDecoration(
              color: value > 0.02
                  ? topAccent.withOpacity(0.14 + value * 0.2)
                  : const Color(0xFF17191E),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: value > 0.02 ? topAccent : Colors.white12,
                width: 1.5,
              ),
            ),
            child: Column(
              children: [
                Container(
                  height: 4,
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: topAccent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const Spacer(),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(value * 100).round()}%',
                  style: TextStyle(fontSize: 10, color: topAccent),
                ),
                const Spacer(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSignalButton({
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 30,
        decoration: BoxDecoration(
          color: active ? _litColor.withOpacity(0.25) : const Color(0xFF17191E),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? _litColor : Colors.white24),
        ),
        child: Icon(
          icon,
          size: 18,
          color: active ? _litColor : Colors.white70,
        ),
      ),
    );
  }

  Widget _buildSideRocker({required String label, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 24,
        height: 48,
        decoration: BoxDecoration(
          color: const Color(0xFF17191E),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.white24),
        ),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ),
    );
  }

  Widget _buildVerticalToggle({
    required VoidCallback onUp,
    required VoidCallback onDown,
  }) {
    return Container(
      width: 28,
      decoration: BoxDecoration(
        color: const Color(0xFF16181D),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          InkWell(
            onTap: onUp,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.arrow_drop_up, size: 18),
            ),
          ),
          InkWell(
            onTap: onDown,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.arrow_drop_down, size: 18),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoundFuncButton({
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? _litColor.withOpacity(0.22) : const Color(0xFF17191E),
          border: Border.all(color: active ? _litColor : Colors.white24),
        ),
        child: Icon(icon, size: 17, color: active ? _litColor : Colors.white70),
      ),
    );
  }

  Widget _buildPillToggle({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? _litColor.withOpacity(0.22) : const Color(0xFF17191E),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: active ? _litColor : Colors.white24),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: active ? _litColor : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _SteeringWheelPainter extends CustomPainter {
  final Color accentColor;
  _SteeringWheelPainter({required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.44;

    final rimPaint = Paint()
      ..color = const Color(0xFF22262E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.11;

    final glowPaint = Paint()
      ..color = accentColor.withOpacity(0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final spokePaint = Paint()
      ..color = const Color(0xFF1C1F26)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.08;

    canvas.drawLine(
      center,
      Offset(center.dx - radius * 0.85, center.dy + radius * 0.1),
      spokePaint,
    );
    canvas.drawLine(
      center,
      Offset(center.dx + radius * 0.85, center.dy + radius * 0.1),
      spokePaint,
    );
    canvas.drawLine(
      center,
      Offset(center.dx, center.dy + radius * 0.9),
      spokePaint,
    );

    canvas.drawCircle(center, radius, rimPaint);
    canvas.drawCircle(center, radius + rimPaint.strokeWidth / 2, glowPaint);
  }

  @override
  bool shouldRepaint(covariant _SteeringWheelPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor;
  }
}
