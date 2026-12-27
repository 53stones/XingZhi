import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'pages/OfflinesafetyPackagePage.dart';

/// 首页 SOS 按钮当前拨打的紧急联系电话
const String sosPhoneNumber = '199292101191';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BackendConfig.load();
  runApp(const XingZhiApp());
}

class XingZhiApp extends StatelessWidget {
  const XingZhiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '行智',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'sans',
        scaffoldBackgroundColor: const Color(0xFF080808),
      ),
      home: const XingZhiHome(),
    );
  }
}

enum AppTab {
  home('首页', Icons.home_rounded),
  messages('消息', Icons.chat_bubble_rounded),
  aid('求助', Icons.medical_services_rounded),
  agent('智能', Icons.psychology_alt_rounded),
  profile('我的', Icons.person_rounded);

  const AppTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class AppColors {
  static const green = Color(0xFFFFD36A);
  static const blue = Color(0xFFFFA12B);
  static const orange = Color(0xFFFF3F1F);
  static const card = Color(0xE8171717);
  static const line = Color(0x5CE0E0E0);
  static const soft = Color(0xE8F2F2F2);
}

class XingZhiHome extends StatefulWidget {
  const XingZhiHome({super.key});

  @override
  State<XingZhiHome> createState() => _XingZhiHomeState();
}

class _XingZhiHomeState extends State<XingZhiHome> {
  AppTab _selectedTab = AppTab.home;
  bool _isDayMode = false;
  bool _isLoggedIn = false;
  String _authToken = '';
  String _username = '';
  String _nickname = '山野行者';
  String _phone = '138****8621';
  String _avatar = '';
  bool _avatarUploading = false;
  int _userId = 0;
  List<EmergencyContact> _emergencyContacts = [];
  LocationResult _location = LocationResult.fallback('正在获取当前位置...');
  bool _locating = true;
  LocationInfo? _locationInfo;
  bool _locationInfoLoading = false;
  int _locationInfoSeq = 0;

  @override
  void initState() {
    super.initState();
    _restoreSession();
    _refreshLocation();
  }

  Future<void> _refreshLocation({bool interactive = false}) async {
    if (mounted) {
      setState(() => _locating = true);
    }
    final result = await LocationService.current(interactive: interactive);
    if (!mounted) {
      return;
    }
    setState(() {
      _location = result;
      _locating = false;
    });
    _loadLocationInfo(result.point);
  }

  /// 根据当前经纬度获取地址、实时天气和风险提醒
  Future<void> _loadLocationInfo(GeoPoint point) async {
    final seq = ++_locationInfoSeq;
    if (mounted) {
      setState(() {
        _locationInfo = null;
        _locationInfoLoading = true;
      });
    }
    try {
      final info = await const BackendApiService().fetchLocationInfo(
        latitude: point.latitude,
        longitude: point.longitude,
      );
      if (!mounted || seq != _locationInfoSeq) {
        return;
      }
      setState(() {
        _locationInfo = info;
        _locationInfoLoading = false;
      });
    } catch (_) {
      if (!mounted || seq != _locationInfoSeq) {
        return;
      }
      setState(() {
        _locationInfo = null;
        _locationInfoLoading = false;
      });
    }
  }

  void _updateLocation(LocationResult result) {
    if (!mounted) {
      return;
    }
    final changed = _location.point.latitude != result.point.latitude ||
        _location.point.longitude != result.point.longitude;
    setState(() {
      _location = result;
      _locating = false;
    });
    if (changed) {
      _loadLocationInfo(result.point);
    }
  }

  void _goToTab(AppTab tab) {
    setState(() => _selectedTab = tab);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final showPhonePreview = constraints.maxWidth >= 700;

          if (showPhonePreview) {
            return DesktopPhonePreview(
              isDayMode: _isDayMode,
          child: _AppSurface(
            isDayMode: _isDayMode,
            page: _buildPage(),
            selectedTab: _selectedTab,
            onChanged: (tab) => setState(() => _selectedTab = tab),
          ),
            );
          }

          return _AppSurface(
            isDayMode: _isDayMode,
          page: _buildPage(),
          selectedTab: _selectedTab,
          onChanged: (tab) => setState(() => _selectedTab = tab),
        );
        },
      ),
    );
  }

  Widget _buildPage() {
    return switch (_selectedTab) {
      AppTab.home => HomePage(
          key: const ValueKey('home'),
          isDayMode: _isDayMode,
          onThemeToggle: () => setState(() => _isDayMode = !_isDayMode),
          authToken: _authToken,
          isLoggedIn: _isLoggedIn,
          avatar: _avatar,
          location: _location,
          locating: _locating,
          locationInfo: _locationInfo,
          locationInfoLoading: _locationInfoLoading,
          onRefreshLocation: () => _refreshLocation(interactive: true),
          onLocationChanged: _updateLocation,
          onSos: _handleSos,
        ),
      AppTab.aid => MutualAidPage(
          key: const ValueKey('aid'),
          isDayMode: _isDayMode,
          authToken: _authToken,
          myAvatar: _avatar,
          location: _location,
          locating: _locating,
          onRefreshLocation: _refreshLocation,
          onLocationChanged: _updateLocation,
        ),
      AppTab.agent => AgentPage(
          key: const ValueKey('agent'),
          isDayMode: _isDayMode,
          authToken: _authToken,
        ),
      AppTab.messages => MessagesPage(
          key: const ValueKey('messages'),
          isDayMode: _isDayMode,
          authToken: _authToken,
          userId: _userId,
          myAvatar: _avatar,
          isLoggedIn: _isLoggedIn,
          onRequireLogin: () => _goToTab(AppTab.profile),
        ),
      AppTab.profile => ProfilePage(
          key: const ValueKey('profile'),
          isDayMode: _isDayMode,
          isLoggedIn: _isLoggedIn,
          userId: _userId,
          authToken: _authToken,
          nickname: _nickname,
          phone: _phone,
          avatar: _avatar,
          avatarUploading: _avatarUploading,
          onAvatarTap: _changeAvatar,
          onAuthSuccess: (session) => _handleAuthSuccess(session),
          onLogout: _handleLogout,
          emergencyContacts: _emergencyContacts,
          onEmergencyContactsChanged: (contacts) {
            setState(() => _emergencyContacts = contacts);
          },
        ),
    };
  }

  // 首页 SOS：暂时改为直接拨打紧急联系电话（打开系统拨号盘并填入号码）
  Future<void> _handleSos(BuildContext pageContext) async {
    final uri = Uri(scheme: 'tel', path: sosPhoneNumber);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && pageContext.mounted) {
        ScaffoldMessenger.of(pageContext).showSnackBar(
          SnackBar(content: Text('无法打开拨号盘，请手动拨打 $sosPhoneNumber')),
        );
      }
    } catch (_) {
      if (pageContext.mounted) {
        ScaffoldMessenger.of(pageContext).showSnackBar(
          SnackBar(content: Text('无法打开拨号盘，请手动拨打 $sosPhoneNumber')),
        );
      }
    }
  }

  void _handleAuthSuccess(AuthSession session, {bool persist = true}) {
    setState(() {
      _isLoggedIn = true;
      _userId = session.id;
      _authToken = session.token;
      _username = session.username;
      _nickname = session.nickname.isNotEmpty ? session.nickname : session.username;
      _phone = session.phone.isNotEmpty ? session.phone : '未绑定手机号';
      _avatar = session.avatar;
    });
    if (persist) {
      _persistSession(session);
    }
    _refreshProfile();
  }

  Future<void> _refreshProfile() async {
    if (!_isLoggedIn || _authToken.isEmpty) {
      return;
    }
    try {
      final profile = await const BackendApiService().fetchProfile(_authToken);
      if (!mounted) {
        return;
      }
      final nickname = profile['nickname']?.toString() ?? '';
      final phone = profile['phone']?.toString() ?? '';
      final avatar = profile['avatar']?.toString() ?? '';
      setState(() {
        if (nickname.isNotEmpty) {
          _nickname = nickname;
        }
        if (phone.isNotEmpty) {
          _phone = phone;
        }
        _avatar = avatar;
      });
      _persistCurrentSession();
    } catch (_) {
      // 离线或网络失败时沿用登录返回的资料
    }
  }

  void _persistCurrentSession() {
    if (!_isLoggedIn || _authToken.isEmpty) {
      return;
    }
    _persistSession(AuthSession(
      id: _userId,
      token: _authToken,
      username: _username,
      nickname: _nickname,
      phone: _phone,
      avatar: _avatar,
    ));
  }

  Future<void> _changeAvatar(BuildContext pageContext) async {
    if (_avatarUploading) {
      return;
    }
    if (!_isLoggedIn || _authToken.isEmpty) {
      ScaffoldMessenger.of(pageContext).showSnackBar(const SnackBar(content: Text('请先登录')));
      return;
    }
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    if (image == null || !mounted) {
      return;
    }
    setState(() => _avatarUploading = true);
    try {
      final profile = await const BackendApiService().uploadAvatar(_authToken, image);
      final avatar = profile['avatar']?.toString() ?? '';
      if (!mounted) {
        return;
      }
      setState(() => _avatar = avatar);
      _persistCurrentSession();
      if (pageContext.mounted) {
        ScaffoldMessenger.of(pageContext).showSnackBar(const SnackBar(content: Text('头像已更新')));
      }
    } catch (e) {
      if (pageContext.mounted) {
        ScaffoldMessenger.of(pageContext).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _avatarUploading = false);
      }
    }
  }

  Future<void> _persistSession(AuthSession session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_session', jsonEncode(session.toJson()));
    } catch (_) {
      // 忽略本地存储失败
    }
  }

  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('auth_session');
      if (raw == null || raw.isEmpty) {
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map && mounted) {
        final session = AuthSession.fromJson(Map<String, dynamic>.from(decoded));
        if (session.token.isNotEmpty) {
          _handleAuthSuccess(session, persist: false);
        }
      }
    } catch (_) {
      // 本地会话损坏时忽略，等待用户重新登录
    }
  }

  void _handleLogout() {
    setState(() {
      _isLoggedIn = false;
      _authToken = '';
      _username = '';
      _userId = 0;
      _nickname = '山野行者';
      _phone = '138****8621';
      _avatar = '';
      _avatarUploading = false;
      _emergencyContacts = [];
    });
    _clearPersistedSession();
  }

  Future<void> _clearPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_session');
    } catch (_) {
      // ignore
    }
  }
}

class DesktopPhonePreview extends StatelessWidget {
  const DesktopPhonePreview({
    required this.child,
    required this.isDayMode,
    super.key,
  });

  final Widget child;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: MountainBackground(isDayMode: isDayMode)),
        Center(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = math.min(390.0, constraints.maxWidth - 48);
              final maxHeight = constraints.maxHeight - 48;
              final width = math.min(maxWidth, maxHeight * 390 / 844);
              final height = width * 844 / 390;

              return Container(
                width: width,
                height: height,
                padding: EdgeInsets.all(width * 0.031),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(width * 0.128),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      isDayMode ? const Color(0xFFE9E1D6) : const Color(0xFF1C1C1C),
                      isDayMode ? const Color(0xFF9D9388) : const Color(0xFF7A7A7A),
                      isDayMode ? const Color(0xFF5C554E) : const Color(0xFF030303),
                      isDayMode ? const Color(0xFFFFFFFF) : const Color(0xFFB8B8B8),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.55),
                      blurRadius: 70,
                      offset: const Offset(0, 34),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(width * 0.103),
                  child: Stack(
                    children: [
Positioned.fill(
  child: MediaQuery(
    data: MediaQuery.of(context).copyWith(
      padding: EdgeInsets.only(top: width * 0.12),
    ),
    child: Navigator(
      pages: [
        MaterialPage(
          key: const ValueKey('phone-root-page'),
          child: child,
        ),
      ],
      onPopPage: (route, result) {
        if (!route.didPop(result)) {
          return false;
        }
        return true;
      },
    ),
  ),
),
                      Positioned(
                        top: width * 0.031,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            width: width * 0.287,
                            height: width * 0.077,
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(width * 0.046),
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
        ),
      ],
    );
  }
}

class _AppSurface extends StatelessWidget {
  const _AppSurface({
    required this.page,
    required this.selectedTab,
    required this.onChanged,
    required this.isDayMode,
  });

  final Widget page;
  final AppTab selectedTab;
  final ValueChanged<AppTab> onChanged;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: MountainBackground(isDayMode: isDayMode)),
        SafeArea(
          // 必须包含底部安全区，否则全面屏手势条/系统导航栏会遮住应用底部导航
          bottom: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Column(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    child: page,
                  ),
                ),
                BottomNavigation(
                  selectedTab: selectedTab,
                  onChanged: onChanged,
                  isDayMode: isDayMode,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({
    required this.isDayMode,
    required this.onThemeToggle,
    required this.authToken,
    required this.isLoggedIn,
    required this.avatar,
    required this.location,
    required this.locating,
    required this.locationInfo,
    required this.locationInfoLoading,
    required this.onRefreshLocation,
    required this.onLocationChanged,
    required this.onSos,
    super.key,
  });

  final bool isDayMode;
  final VoidCallback onThemeToggle;
  final String authToken;
  final bool isLoggedIn;
  final String avatar;
  final LocationResult location;
  final bool locating;
  final LocationInfo? locationInfo;
  final bool locationInfoLoading;
  final Future<void> Function() onRefreshLocation;
  final ValueChanged<LocationResult> onLocationChanged;
  final Future<void> Function(BuildContext context) onSos;

  void _openMap(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapPage(
          isDayMode: isDayMode,
          authToken: authToken,
          myAvatar: avatar,
          initialLocation: location,
          onLocationChanged: onLocationChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxHeight < 680;

        return Padding(
          padding: EdgeInsets.fromLTRB(18, tight ? 8 : 12, 18, tight ? 10 : 14),
          child: Column(
            children: [
              HeaderView(isDayMode: isDayMode, onThemeToggle: onThemeToggle),
              SizedBox(height: tight ? 14 : 20),
              HomeStatusStrip(
                isDayMode: isDayMode,
                location: location,
                locating: locating,
                locationInfo: locationInfo,
                locationInfoLoading: locationInfoLoading,
                onRefreshLocation: onRefreshLocation,
                onOpenMap: () => _openMap(context),
              ),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 300,
                      child: SosButton(compact: tight, onTap: () => onSos(context)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class HeaderView extends StatelessWidget {
  const HeaderView({
    required this.isDayMode,
    required this.onThemeToggle,
    super.key,
  });

  final bool isDayMode;
  final VoidCallback onThemeToggle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '行智',
              style: TextStyle(
                color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '户外安全助手',
              style: TextStyle(
                color: isDayMode ? const Color(0xCC1A120D) : AppColors.soft,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const Spacer(),
        ThemeToggleButton(isDayMode: isDayMode, onThemeToggle: onThemeToggle),
      ],
    );
  }
}

class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({
    required this.isDayMode,
    required this.onThemeToggle,
    super.key,
  });

  final bool isDayMode;
  final VoidCallback onThemeToggle;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isDayMode ? '当前：白天模式' : '当前：黑夜模式',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onThemeToggle,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isDayMode ? const Color(0xFFFFF8EA) : const Color(0xFF1F1F1F),
              shape: BoxShape.circle,
              border: Border.all(
                color: isDayMode ? const Color(0xFFE2C58F) : AppColors.line,
              ),
              boxShadow: [
                BoxShadow(
                  color: isDayMode
                      ? const Color(0xFFFFC15C).withOpacity(0.22)
                      : Colors.black.withOpacity(0.26),
                  blurRadius: 14,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Icon(
              isDayMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              color: isDayMode ? const Color(0xFF9A5600) : Colors.white,
              size: 21,
            ),
          ),
        ),
      ),
    );
  }
}

class HeroBanner extends StatelessWidget {
  const HeroBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI守护户外每一步',
                    style: TextStyle(
                      color: AppColors.green,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '实时环境感知 · 智能风险预判',
                    style: TextStyle(
                      color: AppColors.soft,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 96,
              height: 38,
              child: CustomPaint(painter: MiniMountainPainter()),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeStatusStrip extends StatelessWidget {
  const HomeStatusStrip({
    required this.isDayMode,
    required this.location,
    required this.locating,
    required this.locationInfo,
    required this.locationInfoLoading,
    required this.onRefreshLocation,
    required this.onOpenMap,
    super.key,
  });

  final bool isDayMode;
  final LocationResult location;
  final bool locating;
  final LocationInfo? locationInfo;
  final bool locationInfoLoading;
  final Future<void> Function() onRefreshLocation;
  final VoidCallback onOpenMap;

  String _formatTemp(double? value) {
    if (value == null || !value.isFinite) {
      return '--';
    }
    final rounded = value.roundToDouble();
    if ((value - rounded).abs() < 0.05) {
      return rounded.toInt().toString();
    }
    return value.toStringAsFixed(1);
  }

  IconData _weatherIcon(String icon) {
    switch (icon) {
      case 'sunny':
        return Icons.wb_sunny_rounded;
      case 'partly_cloudy':
        return Icons.wb_cloudy_rounded;
      case 'overcast':
        return Icons.cloud_rounded;
      case 'fog':
        return Icons.blur_on_rounded;
      case 'rain':
        return Icons.grain_rounded;
      case 'snow':
        return Icons.ac_unit_rounded;
      case 'thunder':
        return Icons.flash_on_rounded;
      case 'cloudy':
      default:
        return Icons.cloud_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = isDayMode ? const Color(0xFF1D140C) : Colors.white;
    final secondaryText = isDayMode ? const Color(0xB21D140C) : AppColors.soft;
    final divider = isDayMode ? const Color(0x40A45D09) : AppColors.line;
    final info = locationInfo;
    final loadingInfo = locating || locationInfoLoading;
    final locationLabel = locating
        ? '正在获取当前位置...'
        : (location.isReal ? '当前位置' : '定位未成功 · 暂用默认位置');

    String addressText;
    if (locating) {
      addressText = '正在获取当前位置...';
    } else if (locationInfoLoading) {
      addressText = '正在获取所在地址...';
    } else if (info != null && info.addressAvailable && info.address.trim().isNotEmpty) {
      addressText = info.address.trim();
    } else if (info != null) {
      addressText = '当前坐标附近（地址解析失败）';
    } else {
      addressText = '当前坐标附近（地址与天气暂不可用）';
    }
    final addressDetail = (info?.addressDetail ?? '').trim();

    final weatherReady = info != null && info.weatherAvailable && info.temperature != null;
    final weatherIcon = weatherReady ? _weatherIcon(info.weatherIcon) : Icons.wb_cloudy_rounded;
    final weatherTitle = weatherReady ? '${_formatTemp(info.temperature)}°C' : '--';
    final weatherSubtitle = weatherReady
        ? (info.apparentTemperature != null
            ? '${info.weatherText} · 体感 ${_formatTemp(info.apparentTemperature)}°C'
            : info.weatherText)
        : (loadingInfo ? '天气获取中...' : '天气暂不可用');

    final riskReady = info != null && info.weatherAvailable && info.riskTitle.isNotEmpty;
    final riskLevel = riskReady ? info.riskLevel : 'medium';
    final riskColor = riskLevel == 'high'
        ? AppColors.orange
        : (riskLevel == 'low' ? AppColors.green : AppColors.blue);
    final riskIcon = riskLevel == 'low' ? Icons.verified_rounded : Icons.warning_rounded;
    final riskTitle = riskReady ? info.riskTitle : '风险未知';
    final riskSubtitle = riskReady ? info.riskSubtitle : (loadingInfo ? '风险分析中...' : '留意现场环境');
    final riskAdvice = riskReady ? info.riskAdvice : '';

    return GlassPanel(
      radius: 18,
      isDayMode: isDayMode,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 13, 12, 12),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.location_on_rounded, color: AppColors.blue, size: 22),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              locationLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: secondaryText,
                                fontSize: 11,
                                height: 1.2,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          SignalTag(isDayMode: isDayMode),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        addressText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: primaryText,
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (addressDetail.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          addressDetail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: secondaryText,
                            fontSize: 11,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        locating ? '正在定位...' : location.point.coordText,
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _MiniAction(
                            icon: Icons.map_rounded,
                            label: '附近地图',
                            isDayMode: isDayMode,
                            color: AppColors.blue,
                            onTap: onOpenMap,
                          ),
                          const SizedBox(width: 8),
                          _MiniAction(
                            icon: locating ? Icons.sync_rounded : Icons.my_location_rounded,
                            label: locating ? '定位中...' : '重新定位',
                            isDayMode: isDayMode,
                            color: AppColors.green,
                            onTap: locating ? null : () => onRefreshLocation(),
                          ),
                        ],
                      ),
                      if (!locating && location.message.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          location.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: location.isReal
                                ? secondaryText
                                : (isDayMode ? const Color(0xFFB45309) : AppColors.orange),
                            fontSize: 10.5,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(height: 1, color: divider),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _InlineMetric(
                    icon: weatherIcon,
                    title: weatherTitle,
                    subtitle: weatherSubtitle,
                    color: AppColors.blue,
                    isDayMode: isDayMode,
                  ),
                ),
                Container(width: 1, height: 32, color: divider),
                Expanded(
                  child: _InlineMetric(
                    icon: riskIcon,
                    title: riskTitle,
                    subtitle: riskSubtitle,
                    color: riskColor,
                    isDayMode: isDayMode,
                  ),
                ),
              ],
            ),
            if (riskAdvice.isNotEmpty) ...[
              const SizedBox(height: 9),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isDayMode ? riskColor.withOpacity(0.12) : riskColor.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: riskColor.withOpacity(0.35)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.tips_and_updates_rounded,
                      size: 15,
                      color: isDayMode ? const Color(0xFF8A4A00) : riskColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        riskAdvice,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDayMode ? const Color(0xE61A120D) : AppColors.soft,
                          fontSize: 10.5,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InlineMetric extends StatelessWidget {
  const _InlineMetric({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.isDayMode,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: color, size: 27),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.soft,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ).copyWith(color: isDayMode ? const Color(0xA61D140C) : AppColors.soft),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.icon,
    required this.label,
    required this.isDayMode,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isDayMode;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: isDayMode ? color.withOpacity(0.14) : color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withOpacity(0.42)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: isDayMode ? const Color(0xFF8A4A00) : color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: isDayMode ? const Color(0xFF8A4A00) : color,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LocationCard extends StatelessWidget {
  const LocationCard({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.location_on_rounded, color: AppColors.green, size: 30),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '当前位置',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                      ),
                      Spacer(),
                      SignalTag(),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    '四川省阿坝藏族羌族自治州\n四姑娘山镇 · 海拔 3,250 米\n31.0621°N, 102.8858°E',
                    style: TextStyle(
                      color: AppColors.soft,
                      height: 1.55,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const SizedBox(width: 54, height: 54, child: RadarBadge()),
          ],
        ),
      ),
    );
  }
}

class SignalTag extends StatelessWidget {
  const SignalTag({this.isDayMode = false, super.key});

  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDayMode ? const Color(0xFFFFE8B0) : AppColors.green.withOpacity(0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isDayMode ? const Color(0xFFFFB33D) : Colors.transparent,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          '信号良好',
          style: TextStyle(
            color: isDayMode ? const Color(0xFF7A4300) : AppColors.green,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class WeatherRiskCard extends StatelessWidget {
  const WeatherRiskCard({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.wb_cloudy_rounded, color: Colors.white, size: 34),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('12°C', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                Text('多云转晴', style: TextStyle(color: AppColors.soft, fontSize: 12)),
              ],
            ),
            Container(
              width: 1,
              height: 44,
              margin: const EdgeInsets.symmetric(horizontal: 18),
              color: Colors.white.withOpacity(0.18),
            ),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('风险提醒', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                  Text(
                    '中等风险',
                    style: TextStyle(
                      color: AppColors.orange,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.orange,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.priority_high_rounded, size: 30),
            ),
          ],
        ),
      ),
    );
  }
}

class SosButton extends StatelessWidget {
  const SosButton({this.compact = false, this.onTap, super.key});

  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final outerSize = compact ? 232.0 : 264.0;
    final buttonSize = compact ? 136.0 : 152.0;
    final ringBase = compact ? 136.0 : 152.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: outerSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: outerSize,
                height: outerSize,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Color(0xB8FFB14A),
                      Color(0x52FF3F1F),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              for (var index = 0; index < 3; index++)
                Container(
                  width: ringBase + index * (compact ? 32 : 38),
                  height: ringBase + index * (compact ? 32 : 38),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.orange.withOpacity(0.28 - index * 0.06),
                    ),
                  ),
                ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onTap ?? () {},
                  child: Container(
                    width: buttonSize,
                    height: buttonSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFC15C), Color(0xFFFF3F1F), Color(0xFF8F0E04)],
                      ),
                      border: Border.all(color: Colors.white.withOpacity(0.9), width: 4),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.orange.withOpacity(0.7),
                          blurRadius: 34,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('SOS', style: TextStyle(fontSize: 46, fontWeight: FontWeight.w900)),
                        SizedBox(height: 6),
                        Text('一键求助', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Text(
          '遇到危险，点击拨打 $sosPhoneNumber',
          style: TextStyle(color: AppColors.soft, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class FeatureTile extends StatelessWidget {
  const FeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 110,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 34),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 5),
              Text(
                subtitle,
                style: const TextStyle(color: AppColors.soft, fontSize: 12, height: 1.35),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CompactFeatureTile extends StatelessWidget {
  const CompactFeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: 16,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withOpacity(0.16),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color.withOpacity(0.55)),
              ),
              child: Icon(icon, color: color, size: 25),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.soft,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MutualAidPage extends StatefulWidget {
  const MutualAidPage({
    required this.isDayMode,
    required this.authToken,
    required this.myAvatar,
    required this.location,
    required this.locating,
    required this.onRefreshLocation,
    required this.onLocationChanged,
    super.key,
  });

  final bool isDayMode;
  final String authToken;
  final String myAvatar;
  final LocationResult location;
  final bool locating;
  final Future<void> Function() onRefreshLocation;
  final ValueChanged<LocationResult> onLocationChanged;

  @override
  State<MutualAidPage> createState() => _MutualAidPageState();
}

class _MutualAidPageState extends State<MutualAidPage> {
  static const int _searchRadiusKm = 3;
  static const List<_NeedCategory> _categories = [
    _NeedCategory('急救', Icons.medical_services_rounded, AppColors.orange, 3),
    _NeedCategory('路线', Icons.route_rounded, AppColors.blue, 2),
    _NeedCategory('补给', Icons.water_drop_rounded, AppColors.green, 1),
  ];

  final TextEditingController _descController = TextEditingController();
  final BackendApiService _api = const BackendApiService();
  List<HelpRequest> _requests = [];
  bool _loading = true;
  String _error = '';
  String _selectedCategory = '急救';
  bool _publishing = false;
  int? _respondingId;

  @override
  void initState() {
    super.initState();
    _loadNearby();
  }

  @override
  void didUpdateWidget(covariant MutualAidPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authToken != widget.authToken ||
        oldWidget.location.point.latitude != widget.location.point.latitude ||
        oldWidget.location.point.longitude != widget.location.point.longitude) {
      _loadNearby();
    }
  }

  @override
  void dispose() {
    _descController.dispose();
    super.dispose();
  }

  Future<void> _loadNearby({bool showLoading = true}) async {
    if (widget.authToken.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _requests = [];
          _error = '请先登录后查看附近互助';
        });
      }
      return;
    }
    if (showLoading) {
      setState(() {
        _loading = true;
        _error = '';
      });
    }
    try {
      final list = await _api.fetchNearbyHelp(
        token: widget.authToken,
        latitude: widget.location.point.latitude,
        longitude: widget.location.point.longitude,
        radius: _searchRadiusKm,
        size: 50,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _requests = list;
        _error = '';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _openMap() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapPage(
          isDayMode: widget.isDayMode,
          authToken: widget.authToken,
          myAvatar: widget.myAvatar,
          initialLocation: widget.location,
          onLocationChanged: widget.onLocationChanged,
        ),
      ),
    );
    if (mounted) {
      _loadNearby(showLoading: false);
    }
  }

  Future<void> _publish() async {
    if (_publishing) {
      return;
    }
    if (widget.authToken.isEmpty) {
      _showMessage('请先到「我的」登录后再发布求助');
      return;
    }
    final description = _descController.text.trim();
    if (description.isEmpty) {
      _showMessage('请先描述你需要的帮助');
      return;
    }
    final category = _categories.firstWhere(
      (c) => c.name == _selectedCategory,
      orElse: () => _categories.first,
    );
    setState(() => _publishing = true);
    try {
      var point = widget.location.point;
      if (!widget.location.isReal) {
        final fresh = await LocationService.current();
        point = fresh.point;
        widget.onLocationChanged(fresh);
      }
      await _api.createHelpEvent(
        token: widget.authToken,
        helpType: category.name,
        description: description,
        emergencyLevel: category.emergencyLevel,
        latitude: point.latitude,
        longitude: point.longitude,
        radius: _searchRadiusKm * 1000,
        helpMode: 2,
      );
      if (!mounted) {
        return;
      }
      _descController.clear();
      FocusScope.of(context).unfocus();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF1B1B1B),
          title: const Text('求助已发布', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          content: Text(
            '已使用位置 ${point.coordText} 发布「${category.name}」求助。附近伙伴响应后会在「消息」里与你建立对话。',
            style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.soft),
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.orange,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      if (mounted) {
        _loadNearby(showLoading: false);
      }
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _publishing = false);
      }
    }
  }

  Future<void> _respond(HelpRequest request) async {
    if (_respondingId != null) {
      return;
    }
    if (widget.authToken.isEmpty) {
      _showMessage('请先到「我的」登录后再响应求助');
      return;
    }
    setState(() => _respondingId = request.id);
    try {
      final conversation = await _api.respondHelp(request.id, widget.authToken);
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: conversation.id,
            isDayMode: widget.isDayMode,
            authToken: widget.authToken,
            title: request.requesterName,
            subtitle: '${request.title} · ${request.distanceText}',
            myAvatar: widget.myAvatar,
            otherAvatar: request.requesterAvatar,
          ),
        ),
      );
      if (mounted) {
        _loadNearby(showLoading: false);
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      _showMessage(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _respondingId = null);
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = widget.isDayMode ? const Color(0xFF1A120D) : Colors.white;
    final secondaryText = widget.isDayMode ? const Color(0xB21A120D) : AppColors.soft;
    final fieldFill = widget.isDayMode ? Colors.white.withOpacity(0.64) : Colors.black.withOpacity(0.18);
    final fieldBorder = widget.isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 14),
      children: [
        Row(
          children: [
            Text(
              '附近互助',
              style: TextStyle(
                color: primaryText,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            const Spacer(),
            SignalTag(isDayMode: widget.isDayMode),
          ],
        ),
        const SizedBox(height: 8),
        GlassPanel(
          radius: 16,
          isDayMode: widget.isDayMode,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox(
              height: 172,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: NearbyMapView(
                          isDayMode: widget.isDayMode,
                          userPoint: widget.location.point,
                          requests: _requests,
                          interactive: false,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(13),
                          onTap: _openMap,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: _MapTag(
                        icon: Icons.my_location_rounded,
                        label: widget.locating
                            ? '定位中...'
                            : (widget.location.isReal ? '当前位置' : '默认位置 · 四姑娘山镇'),
                        isDayMode: widget.isDayMode,
                      ),
                    ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: _MapTag(
                        icon: Icons.fullscreen_rounded,
                        label: '全屏地图',
                        isDayMode: widget.isDayMode,
                        onTap: _openMap,
                      ),
                    ),
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: _MapTag(
                        icon: Icons.sos_rounded,
                        label: '${_requests.length} 条待响应求助',
                        isDayMode: widget.isDayMode,
                      ),
                    ),
                    const Positioned(
                      right: 8,
                      bottom: 8,
                      child: _MapAttribution(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        GlassPanel(
          radius: 16,
          isDayMode: widget.isDayMode,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var index = 0; index < _categories.length; index++) ...[
                      if (index > 0) const SizedBox(width: 6),
                      Expanded(
                        child: _NeedChip(
                          icon: _categories[index].icon,
                          label: _categories[index].name,
                          color: _categories[index].color,
                          isDayMode: widget.isDayMode,
                          selected: _selectedCategory == _categories[index].name,
                          onTap: () => setState(() => _selectedCategory = _categories[index].name),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 7),
                Container(
                  constraints: const BoxConstraints(minHeight: 38),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: fieldFill,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: fieldBorder),
                  ),
                  alignment: Alignment.centerLeft,
                  child: TextField(
                    controller: _descController,
                    enabled: !_publishing,
                    maxLines: 1,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _publish(),
                    cursorColor: AppColors.orange,
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      border: InputBorder.none,
                      hintText: '描述你需要的帮助（如：脚踝扭伤，需要冰袋）',
                      hintStyle: TextStyle(
                        color: secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.orange.withOpacity(0.45),
                    ),
                    onPressed: _publishing ? null : _publish,
                    icon: Icon(_publishing ? Icons.hourglass_top_rounded : Icons.add_alert_rounded, size: 18),
                    label: Text(
                      _publishing ? '发布中...' : '发布需求',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        GlassPanel(
          radius: 16,
          isDayMode: widget.isDayMode,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('附近需求', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                    const SizedBox(width: 6),
                    if (!_loading && _error.isEmpty)
                      Text(
                        '${_requests.length} 条 · ${_searchRadiusKm} 公里内',
                        style: TextStyle(color: secondaryText, fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _loading ? null : () => _loadNearby(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Row(
                          children: [
                            Icon(
                              Icons.refresh_rounded,
                              size: 15,
                              color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '刷新',
                              style: TextStyle(
                                color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _error,
                          style: const TextStyle(color: AppColors.orange, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () => _loadNearby(),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                else if (_requests.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      '当前没有附近互助需求，可点击上方「发布需求」寻求帮助',
                      style: TextStyle(color: AppColors.soft, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  )
                else
                  for (final request in _requests)
                    HelpRequestRow(
                      request: request,
                      isDayMode: widget.isDayMode,
                      responding: _respondingId == request.id,
                      onRespond: () => _respond(request),
                      onTap: _openMap,
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class PartnerRow extends StatelessWidget {
  const PartnerRow({
    required this.status,
    required this.distance,
    required this.isDayMode,
    super.key,
  });

  final String status;
  final String distance;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDayMode ? const Color(0xFFFFEED1) : Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_circle_rounded, color: AppColors.green, size: 24),
          const SizedBox(width: 10),
          Text(status, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(
            distance,
            style: TextStyle(
              color: isDayMode ? const Color(0xB21A120D) : AppColors.soft,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: AppColors.green),
        ],
      ),
    );
  }
}

class _NeedCategory {
  const _NeedCategory(this.name, this.icon, this.color, this.emergencyLevel);

  final String name;
  final IconData icon;
  final Color color;
  final int emergencyLevel;
}

class _MapTag extends StatelessWidget {
  const _MapTag({
    required this.icon,
    required this.label,
    required this.isDayMode,
    this.onTap,
    this.color = AppColors.green,
  });

  final IconData icon;
  final String label;
  final bool isDayMode;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: isDayMode ? Colors.white.withOpacity(0.92) : Colors.black.withOpacity(0.64),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isDayMode ? const Color(0x33D9A966) : Colors.white.withOpacity(0.14),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: isDayMode ? const Color(0xFF8A4A00) : color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapAttribution extends StatelessWidget {
  const _MapAttribution();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        '© 高德地图',
        style: TextStyle(color: Colors.white70, fontSize: 8, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class HelpRequest {
  const HelpRequest({
    required this.id,
    required this.title,
    required this.description,
    required this.helpModeName,
    required this.statusName,
    required this.latitude,
    required this.longitude,
    required this.distanceKm,
    required this.emergencyLevel,
    required this.requesterName,
    required this.requesterAvatar,
    required this.createTime,
  });

  final int id;
  final String title;
  final String description;
  final String helpModeName;
  final String statusName;
  final double latitude;
  final double longitude;
  final double? distanceKm;
  final int emergencyLevel;
  final String requesterName;
  final String requesterAvatar;
  final String createTime;

  Color get color => emergencyLevel >= 3
      ? AppColors.orange
      : (emergencyLevel == 2 ? AppColors.blue : AppColors.green);

  String get distanceText {
    final km = distanceKm;
    if (km == null) {
      return '3 公里内';
    }
    if (km < 1) {
      return '${(km * 1000).round()} 米';
    }
    return '${km.toStringAsFixed(1)} 公里';
  }

  String get summary => description.trim().isNotEmpty ? description.trim() : helpModeName;

  factory HelpRequest.fromJson(Map<String, dynamic> json) {
    return HelpRequest(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      title: json['helpType']?.toString() ?? '未知求助',
      description: json['description']?.toString() ?? '',
      helpModeName: json['helpModeName']?.toString() ?? '求助',
      statusName: json['statusName']?.toString() ?? '待响应',
      latitude: double.tryParse(json['latitude']?.toString() ?? '') ??
          LocationService.fallbackPoint.latitude,
      longitude: double.tryParse(json['longitude']?.toString() ?? '') ??
          LocationService.fallbackPoint.longitude,
      distanceKm: double.tryParse(json['distanceKm']?.toString() ?? ''),
      emergencyLevel: int.tryParse(json['emergencyLevel']?.toString() ?? '') ?? 1,
      requesterName: json['requesterName']?.toString() ?? '附近伙伴',
      requesterAvatar: json['requesterAvatar']?.toString() ?? '',
      createTime: json['createTime']?.toString() ?? '',
    );
  }
}

class _NeedChip extends StatelessWidget {
  const _NeedChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.isDayMode,
    this.selected = true,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool isDayMode;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 36,
          decoration: BoxDecoration(
            color: color.withOpacity(selected ? (isDayMode ? 0.2 : 0.18) : 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: color.withOpacity(selected ? 0.8 : 0.25),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: selected ? color : color.withOpacity(0.65), size: 16),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: isDayMode ? const Color(0xFF1A120D) : (selected ? Colors.white : AppColors.soft),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 3),
                Icon(Icons.check_circle_rounded, color: color, size: 13),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class HelpRequestRow extends StatelessWidget {
  const HelpRequestRow({
    required this.request,
    required this.isDayMode,
    this.responding = false,
    this.onRespond,
    this.onTap,
    super.key,
  });

  final HelpRequest request;
  final bool isDayMode;
  final bool responding;
  final VoidCallback? onRespond;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final secondaryText = isDayMode ? const Color(0xB21A120D) : AppColors.soft;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: isDayMode ? const Color(0xFFFFEED1) : Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.08),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: request.color.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: request.color.withOpacity(0.42)),
                  ),
                  child: Icon(Icons.sos_rounded, color: request.color, size: 17),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              request.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            request.distanceText,
                            style: TextStyle(
                              color: isDayMode ? const Color(0xFF8A4A00) : AppColors.blue,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${request.requesterName} · ${request.summary}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  height: 30,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: const Color(0xFF1A120D),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      disabledBackgroundColor: AppColors.green.withOpacity(0.5),
                    ),
                    onPressed: responding ? null : onRespond,
                    child: responding
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF1A120D),
                            ),
                          )
                        : const Text(
                            '响应',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BackendConfig {
  const BackendConfig._();

  static const String _legacyPrefsKey = 'api_base_url';
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: '');

  /// 后端地址在编译时固定：--dart-define=API_BASE_URL=http://<电脑局域网IP>:8080
  /// Android 模拟器未指定时默认 10.0.2.2（访问宿主机），Web/桌面默认 localhost。
  /// App 内不提供修改入口，避免普通用户误改。
  static String get baseUrl {
    if (_envBaseUrl.trim().isNotEmpty) {
      return _normalize(_envBaseUrl);
    }
    if (kIsWeb) {
      return 'http://localhost:8080';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  static Future<void> load() async {
    try {
      // 清理旧版本可能保存过的自定义服务器地址，统一使用编译期地址
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyPrefsKey);
    } catch (_) {
      // 忽略本地存储异常
    }
  }

  static String _normalize(String value) {
    var v = value.trim();
    if (v.isEmpty) {
      return 'http://localhost:8080';
    }
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'http://$v';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }
}

class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  LatLng get latLng => LatLng(latitude, longitude);

  String get coordText =>
      '${latitude.toStringAsFixed(4)}°N, ${longitude.toStringAsFixed(4)}°E';
}

class LocationResult {
  const LocationResult({required this.point, required this.isReal, this.message = ''});

  final GeoPoint point;
  final bool isReal;
  final String message;

  factory LocationResult.fallback([String message = '未获取到定位，已使用默认位置（四姑娘山镇）']) {
    return LocationResult(point: LocationService.fallbackPoint, isReal: false, message: message);
  }
}

/// WGS84（GPS）转 GCJ-02（高德地图瓦片坐标系），避免地图上定位点和求助标记偏移
LatLng wgs84ToGcj02(double lat, double lng) {
  const double a = 6378245.0;
  const double ee = 0.00669342162296594323;
  if (lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271) {
    return LatLng(lat, lng);
  }
  double transformLat(double x, double y) {
    double ret = -100.0 +
        2.0 * x +
        3.0 * y +
        0.2 * y * y +
        0.1 * x * y +
        0.2 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) * 2.0 / 3.0;
    ret += (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) * 2.0 / 3.0;
    ret += (160.0 * math.sin(y / 12.0 * math.pi) + 320 * math.sin(y * math.pi / 30.0)) * 2.0 / 3.0;
    return ret;
  }

  double transformLng(double x, double y) {
    double ret = 300.0 +
        x +
        2.0 * y +
        0.1 * x * x +
        0.1 * x * y +
        0.1 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) * 2.0 / 3.0;
    ret += (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) * 2.0 / 3.0;
    ret += (150.0 * math.sin(x / 12.0 * math.pi) + 300.0 * math.sin(x / 30.0 * math.pi)) * 2.0 / 3.0;
    return ret;
  }

  final dLat = transformLat(lng - 105.0, lat - 35.0);
  final dLng = transformLng(lng - 105.0, lat - 35.0);
  final radLat = lat / 180.0 * math.pi;
  double magic = math.sin(radLat);
  magic = 1 - ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  final newLat = lat + (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * math.pi);
  final newLng = lng + (dLng * 180.0) / (a / sqrtMagic * math.cos(radLat) * math.pi);
  return LatLng(newLat, newLng);
}

class LocationService {
  const LocationService._();

  // 默认演示位置：四川省阿坝州四姑娘山镇
  static const GeoPoint fallbackPoint = GeoPoint(31.0621, 102.8858);
  static const MethodChannel _locationChannel = MethodChannel('org.wl.outdoor.xingzhi/location');

  static Future<Position?> _tryPosition(LocationAccuracy accuracy, int timeoutSeconds) async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: accuracy,
          timeLimit: Duration(seconds: timeoutSeconds),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// 高/中/低三种精度同时请求，谁先成功就返回谁：
  /// 室内 GPS 慢时中/低精度的网络定位可以先返回，没有网络定位时 GPS 可以先返回。
  static Future<Position?> _firstPosition() {
    final attempts = <List<Object>>[
      [LocationAccuracy.high, 9],
      [LocationAccuracy.medium, 9],
      [LocationAccuracy.low, 9],
    ];
    final completer = Completer<Position?>();
    var pending = attempts.length;
    for (final attempt in attempts) {
      final accuracy = attempt[0] as LocationAccuracy;
      final seconds = attempt[1] as int;
      _tryPosition(accuracy, seconds).then((position) {
        if (position != null) {
          if (!completer.isCompleted) {
            completer.complete(position);
          }
        } else {
          pending--;
          if (pending == 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        }
      }).catchError((_) {
        pending--;
        if (pending == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future.timeout(const Duration(seconds: 10), onTimeout: () => null);
  }

  /// Android 原生定位：同时监听系统 GPS 与 NETWORK provider，不依赖 Google Play 服务，
  /// 解决部分国产手机/室内环境下 geolocator 只等待 GPS 导致定位失败的问题。
  static Future<GeoPoint?> _nativeCurrentLocation({bool forceFresh = false}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    try {
      final result = await _locationChannel.invokeMethod<Map>(
        'getCurrentLocation',
        {'timeoutMs': 12000, 'forceFresh': forceFresh},
      );
      if (result == null) {
        return null;
      }
      final lat = (result['latitude'] as num?)?.toDouble();
      final lng = (result['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) {
        return null;
      }
      return GeoPoint(lat, lng);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 原生定位与 geolocator 多精度定位同时进行，谁先拿到有效坐标就用谁。
  static Future<GeoPoint?> _racePositions({bool forceFresh = false}) {
    final tasks = <Future<GeoPoint?>>[
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        _nativeCurrentLocation(forceFresh: forceFresh),
      _firstPosition().then((p) => p == null ? null : GeoPoint(p.latitude, p.longitude)),
    ];
    final completer = Completer<GeoPoint?>();
    var pending = tasks.length;
    for (final task in tasks) {
      task.then((point) {
        if (point != null) {
          if (!completer.isCompleted) {
            completer.complete(point);
          }
        } else {
          pending--;
          if (pending == 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        }
      }).catchError((_) {
        pending--;
        if (pending == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future.timeout(const Duration(seconds: 13), onTimeout: () => null);
  }

  /// 获取当前位置。原生定位 + geolocator 并发竞速，并保留上次定位缓存兜底，
  /// 尽量避免“打开了定位却获取失败”。
  static Future<LocationResult> current({bool interactive = false}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (interactive) {
          try {
            await Geolocator.openLocationSettings();
          } catch (_) {
            // 忽略无法打开设置页的情况
          }
        }
        return LocationResult.fallback('手机定位服务未开启，请打开系统定位后点「重新定位」');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        if (permission == LocationPermission.deniedForever && interactive) {
          try {
            await Geolocator.openAppSettings();
          } catch (_) {
            // 忽略无法打开设置页的情况
          }
          return LocationResult.fallback('请在系统设置中允许「行智」使用定位，返回后点「重新定位」');
        }
        return LocationResult.fallback(
          permission == LocationPermission.deniedForever
              ? '定位权限已被拒绝，请到系统设置中开启后点「重新定位」'
              : '未授予定位权限，请允许「行智」使用定位后点「重新定位」',
        );
      }

      Position? lastKnown;
      try {
        lastKnown = await Geolocator.getLastKnownPosition();
      } catch (_) {
        lastKnown = null;
      }

      final point = await _racePositions(forceFresh: interactive);
      if (point != null) {
        return LocationResult(point: point, isReal: true);
      }

      if (lastKnown != null) {
        final age = DateTime.now().difference(lastKnown.timestamp);
        if (age <= const Duration(minutes: 30)) {
          return LocationResult(
            point: GeoPoint(lastKnown.latitude, lastKnown.longitude),
            isReal: true,
            message: '已使用最近一次定位结果，可点「重新定位」获取最新位置',
          );
        }
      }

      return LocationResult.fallback('定位超时，请移到窗边或空旷处并打开 Wi-Fi / 移动网络后点「重新定位」');
    } catch (_) {
      return LocationResult.fallback('定位失败，请检查定位权限和网络后点「重新定位」');
    }
  }
}

class BackendApiService {
  const BackendApiService();

  Future<AuthSession> login({required String username, required String password}) async {
    final response = await http.post(
      Uri.parse('${BackendConfig.baseUrl}/app/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username,
        'password': password,
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('登录失败：${response.statusCode}');
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['code'] != 200) {
      throw Exception(data['msg']?.toString() ?? '登录失败');
    }
    final result = data['data'];
    if (result is Map<String, dynamic>) {
      return AuthSession.fromJson(result);
    }
    throw Exception('登录返回数据异常');
  }

  Future<AuthSession> register({
    required String username,
    required String password,
    required String nickname,
    required String phone,
  }) async {
    final response = await http.post(
      Uri.parse('${BackendConfig.baseUrl}/app/auth/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username,
        'password': password,
        'nickname': nickname,
        'phone': phone,
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('注册失败：${response.statusCode}');
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['code'] != 200) {
      throw Exception(data['msg']?.toString() ?? '注册失败');
    }
    final result = data['data'];
    if (result is Map<String, dynamic>) {
      return AuthSession.fromJson(result);
    }
    throw Exception('注册返回数据异常');
  }
Future<List<EmergencyContact>> fetchEmergencyContacts({
  required int userId,
  required String token,
}) async {
  final response = await http.get(
    Uri.parse('${BackendConfig.baseUrl}/users/$userId/contact'),
    headers: {
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    },
  );

  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw Exception('查询紧急联系人失败：${response.statusCode}');
  }

  final body = jsonDecode(utf8.decode(response.bodyBytes));

  if (body is! Map || body['code'] != 200) {
    throw Exception(body['msg']?.toString() ?? '查询紧急联系人失败');
  }

  final data = body['data'];

  if (data is! List) {
    return [];
  }

  return data
      .map((item) => EmergencyContact.fromJson(item as Map<String, dynamic>))
      .toList();
}
  Future<String> chatWithAgent(String message, String token, {XFile? image}) async {
    if (token.isEmpty) {
      return '请先登录后再使用行智 Agent。';
    }

    late http.Response response;
    if (image == null) {
      response = await http.post(
        Uri.parse('${BackendConfig.baseUrl}/app/agent/chat'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'message': message}),
      );
    } else {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${BackendConfig.baseUrl}/app/agent/chat'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['message'] = message;
      request.files.add(
        http.MultipartFile.fromBytes(
          'image',
          await image.readAsBytes(),
          filename: image.name.isNotEmpty ? image.name : 'agent-image.jpg',
        ),
      );
      response = await http.Response.fromStream(await request.send());
    }

    if (response.statusCode == 401) {
      return '登录状态已失效，请重新登录。';
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return '后端请求失败：${response.statusCode}';
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['code'] != 200) {
      return data['msg']?.toString() ?? '后端返回错误';
    }

    final result = data['data'];
    if (result is Map<String, dynamic>) {
      final reply = result['reply'];
      if (reply != null && reply.toString().trim().isNotEmpty) {
        return reply.toString();
      }
    }

    return '后端已响应，但没有返回可展示的 reply 字段。';
  }

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> _requestJson(String method, String path, {String token = '', Object? body}) async {
    final uri = Uri.parse('${BackendConfig.baseUrl}$path');
    late http.Response response;
    try {
      if (method == 'GET') {
        response = await http.get(uri, headers: _headers(token)).timeout(const Duration(seconds: 20));
      } else if (method == 'DELETE') {
        response = await http.delete(uri, headers: _headers(token)).timeout(const Duration(seconds: 20));
      } else {
        response = await http
            .post(uri, headers: _headers(token), body: jsonEncode(body ?? <String, dynamic>{}))
            .timeout(const Duration(seconds: 20));
      }
    } on TimeoutException {
      throw Exception('请求超时，请检查手机与后端是否在同一网络，或稍后重试');
    } catch (e) {
      throw Exception('无法连接后端（${BackendConfig.baseUrl}）：${e.toString().replaceFirst('Exception: ', '')}');
    }
    return _parseApiResponse(response);
  }

  dynamic _parseApiResponse(http.Response response) {
    if (response.statusCode == 401) {
      throw Exception('登录状态已失效，请重新登录');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('后端请求失败：${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['code'] != 200) {
      throw Exception(decoded is Map ? (decoded['msg']?.toString() ?? '后端返回错误') : '返回格式异常');
    }
    return decoded['data'];
  }

  Future<Map<String, dynamic>> fetchProfile(String token) async {
    final data = await _requestJson('GET', '/app/profile', token: token);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> uploadAvatar(String token, XFile image) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${BackendConfig.baseUrl}/app/profile/avatar'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.files.add(http.MultipartFile.fromBytes(
      'file',
      await image.readAsBytes(),
      filename: image.name.isNotEmpty ? image.name : 'avatar.jpg',
    ));
    late http.Response response;
    try {
      response = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 30)));
    } on TimeoutException {
      throw Exception('上传超时，请检查网络后重试');
    } catch (e) {
      throw Exception('无法连接后端（${BackendConfig.baseUrl}）：${e.toString().replaceFirst('Exception: ', '')}');
    }
    final data = _parseApiResponse(response);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<ChatMessage> sendChatImage(String token, int conversationId, XFile image, String content) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${BackendConfig.baseUrl}/app/conversations/$conversationId/images'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    final caption = content.trim();
    if (caption.isNotEmpty) {
      request.fields['content'] = caption;
    }
    request.files.add(http.MultipartFile.fromBytes(
      'image',
      await image.readAsBytes(),
      filename: image.name.isNotEmpty ? image.name : 'chat-image.jpg',
    ));
    late http.Response response;
    try {
      response = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 40)));
    } on TimeoutException {
      throw Exception('图片发送超时，请检查网络后重试');
    } catch (e) {
      throw Exception('无法连接后端（${BackendConfig.baseUrl}）：${e.toString().replaceFirst('Exception: ', '')}');
    }
    final data = _parseApiResponse(response);
    return ChatMessage.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<LocationInfo> fetchLocationInfo({required double latitude, required double longitude}) async {
    final data = await _requestJson(
      'GET',
      '/app/location/info?latitude=$latitude&longitude=$longitude',
    );
    return LocationInfo.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<List<HelpRequest>> fetchNearbyHelp({
    required String token,
    required double latitude,
    required double longitude,
    int radius = 3,
    int size = 50,
  }) async {
    final data = await _requestJson(
      'GET',
      '/app/help-events/nearby?latitude=$latitude&longitude=$longitude&radius=$radius&page=1&size=$size',
      token: token,
    );
    final records = data is Map ? (data['records'] as List<dynamic>? ?? const []) : const <dynamic>[];
    final list = records
        .whereType<Map>()
        .map((item) => HelpRequest.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    list.sort((a, b) => (a.distanceKm ?? 9999).compareTo(b.distanceKm ?? 9999));
    return list;
  }

  Future<void> createHelpEvent({
    required String token,
    required String helpType,
    required String description,
    required int emergencyLevel,
    required double latitude,
    required double longitude,
    int radius = 3000,
    int helpMode = 2,
  }) async {
    await _requestJson('POST', '/app/help-events', token: token, body: {
      'helpMode': helpMode,
      'helpType': helpType,
      'emergencyLevel': emergencyLevel,
      'description': description,
      'latitude': latitude,
      'longitude': longitude,
      'radius': radius,
    });
  }

  Future<Conversation> respondHelp(int helpId, String token) async {
    final data = await _requestJson('POST', '/app/help-responses/help-events/$helpId', token: token);
    final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    final conversationId = int.tryParse(map['conversationId']?.toString() ?? '');
    if (conversationId == null) {
      // 兜底：如果响应接口没有直接返回 conversationId，再按求助 ID 获取会话
      return openConversationByHelp(token, helpId);
    }
    return Conversation(
      id: conversationId,
      helpId: helpId,
      helpType: map['helpType']?.toString() ?? '互助对话',
      helpStatus: 1,
      helpStatusName: '已响应',
      otherUserId: 0,
      otherName: '',
      otherPhone: '',
      otherAvatar: '',
      lastMessage: null,
      lastMessageTime: null,
      unreadCount: 0,
      createTime: null,
    );
  }

  Future<Conversation> openConversationByHelp(String token, int helpId) async {
    final data = await _requestJson('POST', '/app/conversations/help/$helpId', token: token);
    return Conversation.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<List<Conversation>> fetchConversations(String token) async {
    final data = await _requestJson('GET', '/app/conversations', token: token);
    final list = data is List ? data : const <dynamic>[];
    return list
        .whereType<Map>()
        .map((item) => Conversation.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<List<ChatMessage>> fetchMessages(String token, int conversationId, {int? afterId}) async {
    final suffix = afterId == null ? '' : '?afterId=$afterId';
    final data = await _requestJson('GET', '/app/conversations/$conversationId/messages$suffix', token: token);
    final list = data is List ? data : const <dynamic>[];
    return list
        .whereType<Map>()
        .map((item) => ChatMessage.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> deleteConversation(String token, int conversationId) async {
    await _requestJson('DELETE', '/app/conversations/$conversationId', token: token);
  }

  Future<ChatMessage> sendChatMessage(String token, int conversationId, String content) async {
    final data = await _requestJson(
      'POST',
      '/app/conversations/$conversationId/messages',
      token: token,
      body: {'content': content},
    );
    return ChatMessage.fromJson(Map<String, dynamic>.from(data as Map));
  }
}

class LocationInfo {
  const LocationInfo({
    required this.address,
    required this.addressDetail,
    required this.addressAvailable,
    required this.elevation,
    required this.weatherAvailable,
    required this.temperature,
    required this.apparentTemperature,
    required this.humidity,
    required this.weatherText,
    required this.weatherIcon,
    required this.windGusts,
    required this.tempMax,
    required this.tempMin,
    required this.updatedAt,
    required this.riskLevel,
    required this.riskTitle,
    required this.riskSubtitle,
    required this.riskAdvice,
  });

  final String address;
  final String addressDetail;
  final bool addressAvailable;
  final double? elevation;
  final bool weatherAvailable;
  final double? temperature;
  final double? apparentTemperature;
  final int? humidity;
  final String weatherText;
  final String weatherIcon;
  final double? windGusts;
  final double? tempMax;
  final double? tempMin;
  final String updatedAt;
  final String riskLevel;
  final String riskTitle;
  final String riskSubtitle;
  final String riskAdvice;

  factory LocationInfo.fromJson(Map<String, dynamic> json) {
    return LocationInfo(
      address: json['address']?.toString() ?? '',
      addressDetail: json['addressDetail']?.toString() ?? '',
      addressAvailable: json['addressAvailable'] == true,
      elevation: double.tryParse(json['elevation']?.toString() ?? ''),
      weatherAvailable: json['weatherAvailable'] == true,
      temperature: double.tryParse(json['temperature']?.toString() ?? ''),
      apparentTemperature: double.tryParse(json['apparentTemperature']?.toString() ?? ''),
      humidity: int.tryParse(json['humidity']?.toString() ?? ''),
      weatherText: json['weatherText']?.toString() ?? '',
      weatherIcon: json['weatherIcon']?.toString() ?? 'cloudy',
      windGusts: double.tryParse(json['windGusts']?.toString() ?? ''),
      tempMax: double.tryParse(json['tempMax']?.toString() ?? ''),
      tempMin: double.tryParse(json['tempMin']?.toString() ?? ''),
      updatedAt: json['updatedAt']?.toString() ?? '',
      riskLevel: json['riskLevel']?.toString() ?? 'medium',
      riskTitle: json['riskTitle']?.toString() ?? '风险未知',
      riskSubtitle: json['riskSubtitle']?.toString() ?? '留意现场环境',
      riskAdvice: json['riskAdvice']?.toString() ?? '',
    );
  }
}

class Conversation {
  const Conversation({
    required this.id,
    required this.helpId,
    required this.helpType,
    required this.helpStatus,
    required this.helpStatusName,
    required this.otherUserId,
    required this.otherName,
    required this.otherPhone,
    required this.otherAvatar,
    required this.lastMessage,
    required this.lastMessageTime,
    required this.unreadCount,
    required this.createTime,
  });

  final int id;
  final int helpId;
  final String helpType;
  final int helpStatus;
  final String helpStatusName;
  final int otherUserId;
  final String otherName;
  final String otherPhone;
  final String otherAvatar;
  final String? lastMessage;
  final String? lastMessageTime;
  final int unreadCount;
  final String? createTime;

  factory Conversation.fromJson(Map<String, dynamic> json) {
    return Conversation(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      helpId: int.tryParse(json['helpId']?.toString() ?? '') ?? 0,
      helpType: json['helpType']?.toString() ?? '互助对话',
      helpStatus: int.tryParse(json['helpStatus']?.toString() ?? '') ?? 0,
      helpStatusName: json['helpStatusName']?.toString() ?? '',
      otherUserId: int.tryParse(json['otherUserId']?.toString() ?? '') ?? 0,
      otherName: json['otherName']?.toString() ?? '互助伙伴',
      otherPhone: json['otherPhone']?.toString() ?? '',
      otherAvatar: json['otherAvatar']?.toString() ?? '',
      lastMessage: json['lastMessage']?.toString(),
      lastMessageTime: json['lastMessageTime']?.toString(),
      unreadCount: int.tryParse(json['unreadCount']?.toString() ?? '') ?? 0,
      createTime: json['createTime']?.toString(),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.receiverId,
    required this.content,
    required this.imageUrl,
    required this.mine,
    required this.createTime,
  });

  final int id;
  final int conversationId;
  final int senderId;
  final int receiverId;
  final String content;
  final String? imageUrl;
  final bool mine;
  final String? createTime;

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      conversationId: int.tryParse(json['conversationId']?.toString() ?? '') ?? 0,
      senderId: int.tryParse(json['senderId']?.toString() ?? '') ?? 0,
      receiverId: int.tryParse(json['receiverId']?.toString() ?? '') ?? 0,
      content: json['content']?.toString() ?? '',
      imageUrl: json['imageUrl']?.toString(),
      mine: json['mine'] == true || json['mine']?.toString() == 'true',
      createTime: json['createTime']?.toString(),
    );
  }
}

String formatChatTime(String? value, {bool short = false}) {
  if (value == null || value.isEmpty) {
    return '';
  }
  final normalized = value.replaceFirst('T', ' ');
  if (normalized.length >= 16) {
    return short ? normalized.substring(11, 16) : normalized.substring(5, 16);
  }
  return normalized;
}

/// 后端返回的图片地址是相对路径（/uploads/...），拼上后端地址后加载
String resolveMediaUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  return '${BackendConfig.baseUrl}${trimmed.startsWith('/') ? '' : '/'}$trimmed';
}

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    required this.size,
    required this.avatarUrl,
    required this.isDayMode,
    this.fallbackIcon = Icons.person_rounded,
    super.key,
  });

  final double size;
  final String? avatarUrl;
  final bool isDayMode;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final url = resolveMediaUrl(avatarUrl ?? '');
    final background = isDayMode ? const Color(0xFFFFE7B8) : Colors.white.withOpacity(0.1);
    final foreground = isDayMode ? const Color(0xFF8A4A00) : AppColors.green;
    final fallback = Icon(fallbackIcon, color: foreground, size: size * 0.56);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: background,
        shape: BoxShape.circle,
        border: Border.all(color: foreground.withOpacity(0.3)),
      ),
      child: url.isEmpty
          ? Center(child: fallback)
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Center(child: fallback),
              loadingBuilder: (context, child, progress) {
                if (progress == null) {
                  return child;
                }
                return Center(
                  child: SizedBox(
                    width: size * 0.35,
                    height: size * 0.35,
                    child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
                  ),
                );
              },
            ),
    );
  }
}

class AuthSession {
  const AuthSession({
    required this.id,
    required this.token,
    required this.username,
    required this.nickname,
    required this.phone,
    this.avatar = '',
  });

  final int id;
  final String token;
  final String username;
  final String nickname;
  final String phone;
  final String avatar;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      id: int.tryParse(
      (json['id']??json['userId'])?.toString() ?? '',) ?? 0,
      token: json['token']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      nickname: json['nickname']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'token': token,
        'username': username,
        'nickname': nickname,
        'phone': phone,
        'avatar': avatar,
      };
}

class EmergencyContact {
  String name;
  String phone;
  String relation;

  EmergencyContact({
    required this.name,
    required this.phone,
    this.relation = '',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'phone': phone,
        'relation': relation,
      };

  factory EmergencyContact.fromJson(Map<String, dynamic> json) {
    return EmergencyContact(
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      relation: json['relation']?.toString() ?? json['relationType']?.toString() ?? '',
    );
  }
}

class _AgentChatEntry {
  const _AgentChatEntry({
    required this.fromAgent,
    required this.text,
    this.tool = false,
  });

  final bool fromAgent;
  final String text;
  final bool tool;
}

class AgentPage extends StatefulWidget {
  const AgentPage({required this.isDayMode, required this.authToken, super.key});

  final bool isDayMode;
  final String authToken;

  @override
  State<AgentPage> createState() => _AgentPageState();
}

class _AgentPageState extends State<AgentPage> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final BackendApiService _apiService = const BackendApiService();
  final ImagePicker _imagePicker = ImagePicker();
  final List<_AgentChatEntry> _messages = [
    const _AgentChatEntry(fromAgent: true, text: '您好，行智Agent很高兴为您服务！'),
  ];
  bool _isSending = false;
  XFile? _selectedImage;

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) {
        return;
      }
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _send([String? preset]) async {
    final question = (preset ?? _controller.text).trim();
    final image = _selectedImage;
    if ((question.isEmpty && image == null) || _isSending) {
      return;
    }

    _controller.clear();
    setState(() {
      _isSending = true;
      _selectedImage = null;
      _messages.add(_AgentChatEntry(
        fromAgent: false,
        text: image == null ? question : '${question.isEmpty ? '请分析这张图片' : question}\n[已附图片]',
      ));
      _messages.add(const _AgentChatEntry(fromAgent: true, text: '正在连接行智后端分析...'));
    });
    _scrollToBottom();

    String answer;
    try {
      answer = await _apiService.chatWithAgent(
        question.isEmpty ? '请分析这张图片' : question,
        widget.authToken,
        image: image,
      );
    } catch (error) {
      answer = '后端 Agent 调用异常：$error';
    }
    if (!mounted) {
      return;
    }

    setState(() {
      _isSending = false;
      _messages.removeLast();
      _messages.add(_AgentChatEntry(fromAgent: true, text: answer));
    });
    _scrollToBottom();
  }

  Future<void> _pickImage() async {
    if (_isSending) {
      return;
    }
    final image = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 78,
      maxWidth: 1600,
    );
    if (image == null || !mounted) {
      return;
    }
    setState(() => _selectedImage = image);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
      child: Column(
        children: [
          AgentHeader(isDayMode: widget.isDayMode),
          const SizedBox(height: 8),
          Expanded(
            child: GlassPanel(
              radius: 16,
              isDayMode: widget.isDayMode,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 9, 9, 8),
                child: Column(
                  children: [
                    Expanded(
                      child: ListView(
                        controller: _scrollController,
                        padding: const EdgeInsets.only(bottom: 2),
                        children: [
                          for (final message in _messages)
                            if (message.tool)
                              AgentToolCard(isDayMode: widget.isDayMode)
                            else
                              AgentMessageBubble(
                                isDayMode: widget.isDayMode,
                                fromAgent: message.fromAgent,
                                text: message.text,
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    AgentInputBar(
                      isDayMode: widget.isDayMode,
                      controller: _controller,
                      enabled: !_isSending,
                      selectedImageName: _selectedImage?.name,
                      onPickImage: _pickImage,
                      onClearImage: () => setState(() => _selectedImage = null),
                      onSend: () => _send(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AgentHeader extends StatelessWidget {
  const AgentHeader({required this.isDayMode, super.key});

  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const AgentAvatar(size: 40),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '行智 Agent',
                style: TextStyle(
                  color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '在线 · 正在守护',
                style: TextStyle(
                  color: isDayMode ? const Color(0xB21A120D) : AppColors.soft,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.green.withOpacity(0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.green.withOpacity(0.42)),
          ),
          child: const Text(
            '已连接',
            style: TextStyle(color: AppColors.green, fontSize: 10, fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }
}

class AgentMessageBubble extends StatelessWidget {
  const AgentMessageBubble({
    required this.isDayMode,
    required this.fromAgent,
    required this.text,
    super.key,
  });

  final bool isDayMode;
  final bool fromAgent;
  final String text;

  @override
  Widget build(BuildContext context) {
    final bubbleColor = fromAgent
        ? (isDayMode ? const Color(0xFFFFEED1) : Colors.white.withOpacity(0.07))
        : AppColors.orange;
    final textColor = fromAgent
        ? (isDayMode ? const Color(0xFF1A120D) : Colors.white)
        : Colors.white;

    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 210),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bubbleColor,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(14),
          bottomLeft: Radius.circular(fromAgent ? 4 : 14),
          bottomRight: Radius.circular(fromAgent ? 14 : 4),
        ),
        border: fromAgent
            ? Border.all(color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1))
            : null,
      ),
      child: Text(
        text,
        style: TextStyle(color: textColor, fontSize: 12, height: 1.34, fontWeight: FontWeight.w700),
      ),
    );
    //agent对话框边界
    return Padding(
      padding: const EdgeInsets.only(bottom: 9,top: 5),
      child: Row(
        mainAxisAlignment: fromAgent ? MainAxisAlignment.start : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: fromAgent
            ? [
                const AgentAvatar(size: 26),
                const SizedBox(width: 7),
                Flexible(child: bubble),
              ]
            : [
                Flexible(child: bubble),
                const SizedBox(width: 7),
                UserChatAvatar(isDayMode: isDayMode),
              ],
      ),
    );
  }
}

class UserChatAvatar extends StatelessWidget {
  const UserChatAvatar({required this.isDayMode, super.key});

  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: isDayMode ? const Color(0xFFFFE7B8) : Colors.white.withOpacity(0.1),
        shape: BoxShape.circle,
        border: Border.all(
          color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.12),
        ),
      ),
      child: Icon(
        Icons.person_rounded,
        color: isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
        size: 16,
      ),
    );
  }
}

class AgentToolCard extends StatelessWidget {
  const AgentToolCard({required this.isDayMode, super.key});

  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDayMode ? const Color(0xFFFFF6E8) : Colors.black.withOpacity(0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1)),
      ),
      child: Row(
        children: [
          const Icon(Icons.route_rounded, color: AppColors.blue, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '已调用路线、天气、海拔工具',
              style: TextStyle(
                color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const Icon(Icons.check_circle_rounded, color: AppColors.green, size: 18),
        ],
      ),
    );
  }
}

class AgentQuickActions extends StatelessWidget {
  const AgentQuickActions({required this.isDayMode, required this.onAction, super.key});

  final bool isDayMode;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _AgentQuickChip(
            icon: Icons.shield_rounded,
            label: '评估风险',
            isDayMode: isDayMode,
            onTap: () => onAction('评估当前风险'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _AgentQuickChip(
            icon: Icons.medical_services_rounded,
            label: '急救建议',
            isDayMode: isDayMode,
            onTap: () => onAction('给我急救建议'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _AgentQuickChip(
            icon: Icons.map_rounded,
            label: '路线建议',
            isDayMode: isDayMode,
            onTap: () => onAction('推荐安全路线'),
          ),
        ),
      ],
    );
  }
}

class _AgentQuickChip extends StatelessWidget {
  const _AgentQuickChip({
    required this.icon,
    required this.label,
    required this.isDayMode,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isDayMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          height: 34,
          decoration: BoxDecoration(
            color: isDayMode ? const Color(0xFFFFE7B8) : AppColors.green.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: isDayMode ? const Color(0xFF8A4A00) : AppColors.green, size: 15),
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(
                  color: isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AgentInputBar extends StatelessWidget {
  const AgentInputBar({
    required this.isDayMode,
    required this.controller,
    required this.enabled,
    required this.onPickImage,
    required this.onClearImage,
    required this.onSend,
    this.selectedImageName,
    super.key,
  });

  final bool isDayMode;
  final TextEditingController controller;
  final bool enabled;
  final String? selectedImageName;
  final VoidCallback onPickImage;
  final VoidCallback onClearImage;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final hasImage = selectedImageName != null && selectedImageName!.isNotEmpty;
    return Container(
      height: hasImage ? 75 : 45,
      padding: const EdgeInsets.only(left: 8, right: 5, top: 5, bottom: 5),
      decoration: BoxDecoration(
        color: isDayMode ? Colors.white.withOpacity(0.72) : Colors.black.withOpacity(0.22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (hasImage) ...[
            Row(
              children: [
                const Icon(Icons.image_rounded, color: AppColors.orange, size: 15),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    selectedImageName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isDayMode ? const Color(0xCC1A120D) : AppColors.soft,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: enabled ? onClearImage : null,
                  child: Icon(
                    Icons.close_rounded,
                    color: isDayMode ? const Color(0x991A120D) : AppColors.soft,
                    size: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
          ],
          Row(
            children: [
              GestureDetector(
                onTap: enabled ? onPickImage : null,
                child: SizedBox(
                  width: 28,
                  height: 30,
                  child: Icon(
                    Icons.add_photo_alternate_rounded,
                    color: isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                    size: 20,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  maxLines: 1,
                  onSubmitted: (_) => onSend(),
                  cursorColor: AppColors.orange,
                  textAlignVertical: TextAlignVertical.center,
                  style: TextStyle(
                    color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    contentPadding: EdgeInsets.only(top:0,bottom:3),
                    border: InputBorder.none,
                    hintText: hasImage ? '补充图片说明...' : '问问行智 Agent...',
                    hintStyle: TextStyle(
                      color: isDayMode ? const Color(0x991A120D) : AppColors.soft,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              GestureDetector(
                onTap: enabled ? onSend : null,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: AppColors.orange,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    enabled ? Icons.arrow_upward_rounded : Icons.hourglass_top_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class AgentAction {
  const AgentAction(this.title, this.subtitle, this.icon, this.color);

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}

class AgentActionRow extends StatelessWidget {
  const AgentActionRow({required this.action, required this.isDayMode, super.key});

  final AgentAction action;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: 15,
      isDayMode: isDayMode,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: action.color.withOpacity(0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(action.icon, color: action.color, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(action.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text(
                    action.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.soft, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.soft),
          ],
        ),
      ),
    );
  }
}

class EmergencyContactsPage extends StatefulWidget {
  const EmergencyContactsPage({
    required this.isDayMode,
    required this.contacts,
    required this.onContactsChanged,
    super.key,
  });

  final bool isDayMode;
  final List<EmergencyContact> contacts;
  final ValueChanged<List<EmergencyContact>> onContactsChanged;

  @override
  State<EmergencyContactsPage> createState() => _EmergencyContactsPageState();
}

class _EmergencyContactsPageState extends State<EmergencyContactsPage> {
  late List<EmergencyContact> _contacts;

  @override
  void initState() {
    super.initState();
    _contacts = List<EmergencyContact>.from(widget.contacts);
  }

  void _addContact() {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final relationController = TextEditingController();

showDialog(
  context: context,
  useRootNavigator: false,
  barrierColor: Colors.black.withOpacity(0.45),
  builder: (ctx) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        backgroundColor: const Color(0xFF1C1C1C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('添加紧急联系人', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: '姓名',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: '手机号',
                prefixIcon: Icon(Icons.phone_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: relationController,
              decoration: const InputDecoration(
                labelText: '关系',
                prefixIcon: Icon(Icons.favorite_border_rounded),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameController.text.trim();
              final phone = phoneController.text.trim();
              if (name.isEmpty || phone.isEmpty) return;

              setState(() {
                _contacts.add(EmergencyContact(
                  name: name,
                  phone: phone,
                  relation: relationController.text.trim(),
                ));
              });
              widget.onContactsChanged(_contacts);
              Navigator.pop(ctx);
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  void _deleteContact(int index) {
    showDialog(
      context: context,
      useRootNavigator: false,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        backgroundColor: const Color(0xFF1C1C1C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('确认删除', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text('确定要删除紧急联系人「${_contacts[index].name}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
            onPressed: () {
              setState(() => _contacts.removeAt(index));
              widget.onContactsChanged(_contacts);
              Navigator.pop(ctx);
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = widget.isDayMode ? const Color(0xFF1D140C) : Colors.white;
    final secondaryText = widget.isDayMode ? const Color(0xB21D140C) : AppColors.soft;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: widget.isDayMode
                          ? const Color(0xFFFFF7E8)
                          : const Color(0xFF1F1F1F),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Icon(Icons.arrow_back_rounded,
                        color: primaryText, size: 20),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Text(
                '紧急联系人',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: primaryText,
                ),
              ),
              const Spacer(),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _addContact,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.orange.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.orange.withOpacity(0.5)),
                    ),
                    child: const Icon(Icons.add_rounded,
                        color: AppColors.orange, size: 22),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_contacts.isEmpty)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.contact_emergency_rounded,
                        size: 64, color: AppColors.soft.withOpacity(0.4)),
                    const SizedBox(height: 14),
                    Text(
                      '暂无紧急联系人',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: secondaryText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '添加紧急联系人以便在户外遇到危险时快速求助',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: secondaryText.withOpacity(0.7),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                itemCount: _contacts.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final contact = _contacts[index];
return GlassPanel(
  radius: 16,
  isDayMode: widget.isDayMode,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.orange.withOpacity(0.16),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.orange.withOpacity(0.42),
            ),
          ),
          child: const Icon(
            Icons.person_rounded,
            color: AppColors.orange,
            size: 24,
          ),
        ),

        const SizedBox(width: 14),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      contact.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: primaryText,
                      ),
                    ),
                  ),

                  if (contact.relation.isNotEmpty)
                    const SizedBox(width: 8),

                  if (contact.relation.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 62),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.green.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.green.withOpacity(0.36),
                          ),
                        ),
                        child: Text(
                          contact.relation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.green,
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 3),

              Text(
                contact.phone,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: secondaryText,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(width: 10),

        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _deleteContact(index),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.orange.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                color: AppColors.orange,
                size: 18,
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
            ),
        ],
      ),
    );
  }
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    required this.isDayMode,
    required this.isLoggedIn,
    required this.nickname,
    required this.userId,
    required this.authToken,
    required this.phone,
    this.avatar = '',
    this.avatarUploading = false,
    this.onAvatarTap,
    required this.onAuthSuccess,
    required this.onLogout,
    required this.emergencyContacts,
    required this.onEmergencyContactsChanged,
    super.key,
  });
  final bool isDayMode;
  final bool isLoggedIn;
  final int userId;
  final String authToken;
  final String nickname;
  final String phone;
  final String avatar;
  final bool avatarUploading;
  final Future<void> Function(BuildContext context)? onAvatarTap;
  final ValueChanged<AuthSession> onAuthSuccess;
  final VoidCallback onLogout;
  final List<EmergencyContact> emergencyContacts;
  final ValueChanged<List<EmergencyContact>> onEmergencyContactsChanged;

  @override
  Widget build(BuildContext context) {
    if (!isLoggedIn) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 30, 18, 18),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 286),
            child: _LoginPanel(isDayMode: isDayMode, onAuthSuccess: onAuthSuccess),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 700;
        final gap = compact ? 5.0 : 16.0;

        final content = Column(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            children: [
              _SignedInProfile(
                isDayMode: isDayMode,
                expanded: !compact,
                nickname: nickname,
                phone: phone,
                avatarUrl: avatar,
                uploading: avatarUploading,
                onAvatarTap: onAvatarTap,
              ),
              SizedBox(height: gap),
              _ProfileSection(
                isDayMode: isDayMode,
                expanded: !compact,
                children: [
ProfileActionRow(
  icon: Icons.contact_emergency_rounded,
  title: '紧急联系人',
  isDayMode: isDayMode,
  color: AppColors.orange,
  onTap: () async {
  try {
    final contacts = await const BackendApiService().fetchEmergencyContacts(
      userId: userId,
      token: authToken,
    );

    onEmergencyContactsChanged(contacts);

    if (!context.mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Positioned.fill(
                child: MountainBackground(isDayMode: isDayMode),
              ),
              SafeArea(
                bottom: false,
                child: EmergencyContactsPage(
                  isDayMode: isDayMode,
                  contacts: contacts,
                  onContactsChanged: onEmergencyContactsChanged,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  } catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ),
    );
  }
},
),
/*
const ProfileActionRow(
icon: Icons.offline_bolt_rounded,
title: '离线安全包',
color: AppColors.blue,
),
*/
ProfileActionRow(
  icon: Icons.offline_bolt_rounded,
  title: '离线安全包',
  isDayMode: isDayMode,
  color: AppColors.blue,
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Positioned.fill(
                child: MountainBackground(isDayMode: isDayMode),
              ),
              SafeArea(
                bottom: false,
                child: OfflineSafetyPackagePage(
                  isDayMode: isDayMode,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  },
),
                  ProfileActionRow(
                  icon: Icons.medical_information_rounded,
                  title: '健康档案',
                  color: AppColors.green,
                  isDayMode: isDayMode,
                  ),
                ],
              ),
              SizedBox(height: gap),
              _ProfileSection(
                isDayMode: isDayMode,
                expanded: !compact,
                children: [
                  ProfileActionRow(
                    icon: Icons.notifications_active_rounded,
                    title: '通知与提醒',
                    isDayMode: isDayMode,
                    color: AppColors.green,
                  ),
                  ProfileActionRow(
                    icon: Icons.privacy_tip_rounded,
                    title: '隐私与权限',
                    isDayMode: isDayMode,
                    color: AppColors.orange,
                  ),
                ],
              ),
              if (compact) const SizedBox(height: 12) else const Spacer(),
              LogoutButton(onPressed: onLogout, expanded: !compact),
            ],
        );

        return Padding(
          padding: EdgeInsets.fromLTRB(18, compact ? 18 : 18, 18, compact ? 6 : 14),
          child: compact
              ? SingleChildScrollView(child: content)
              : content,
        );
      },
    );
  }
}

class LogoutButton extends StatelessWidget {
  const LogoutButton({required this.onPressed, this.expanded = false, super.key});

  final VoidCallback onPressed;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onPressed,
        child: Container(
          width: double.infinity,
          height: expanded ? 44 : 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.orange.withOpacity(0.76), width: 1.2),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout_rounded, color: AppColors.orange, size: 18),
              SizedBox(width: 7),
              Text(
                '退出登录',
                style: TextStyle(
                  color: AppColors.orange,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoginPanel extends StatefulWidget {
  const _LoginPanel({required this.isDayMode, required this.onAuthSuccess});

  final bool isDayMode;
  final ValueChanged<AuthSession> onAuthSuccess;

  @override
  State<_LoginPanel> createState() => _LoginPanelState();
}

class _LoginPanelState extends State<_LoginPanel> {
  final TextEditingController _usernameController = TextEditingController(text: '');
  final TextEditingController _passwordController = TextEditingController(text: '');
  final TextEditingController _nicknameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  bool _isRegister = false;
  bool _isSubmitting = false;
  String _message = '';

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _nicknameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    final nickname = _nicknameController.text.trim();
    final phone = _phoneController.text.trim();

    if (username.isEmpty || password.isEmpty) {
      setState(() => _message = '请输入用户名和密码');
      return;
    }
    if (_isRegister && (nickname.isEmpty || phone.isEmpty)) {
      setState(() => _message = '请输入昵称和手机号');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _message = '';
    });

    try {
      final api = const BackendApiService();
      final session = _isRegister
          ? await api.register(
              username: username,
              password: password,
              nickname: nickname,
              phone: phone,
            )
          : await api.login(username: username, password: password);
      if (!mounted) {
        return;
      }
      widget.onAuthSuccess(session);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: 18,
      isDayMode: widget.isDayMode,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _Avatar(size: 42, isLoggedIn: false, isDayMode: widget.isDayMode),
            const SizedBox(height: 8),
            Text(
              _isRegister ? '注册账号' : '账号登录',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: widget.isDayMode ? const Color(0xFF1A120D) : Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            _AuthInput(
              controller: _usernameController,
              hint: '用户名',
              icon: Icons.person_rounded,
              isDayMode: widget.isDayMode,
            ),
            const SizedBox(height: 8),
            _AuthInput(
              controller: _passwordController,
              hint: '密码',
              icon: Icons.lock_rounded,
              obscureText: true,
              isDayMode: widget.isDayMode,
            ),
            if (_isRegister) ...[
              const SizedBox(height: 8),
              _AuthInput(
                controller: _nicknameController,
                hint: '昵称',
                icon: Icons.badge_rounded,
                isDayMode: widget.isDayMode,
              ),
              const SizedBox(height: 8),
              _AuthInput(
                controller: _phoneController,
                hint: '手机号',
                icon: Icons.phone_rounded,
                keyboardType: TextInputType.phone,
                isDayMode: widget.isDayMode,
              ),
            ],
            if (_message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.orange, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 36,
              child: FilledButton.icon(
                onPressed: _isSubmitting ? null : _submit,
                icon: Icon(_isRegister ? Icons.person_add_rounded : Icons.login_rounded),
                label: Text(
                  _isSubmitting ? '请稍候' : (_isRegister ? '注册并登录' : '登录'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.orange,
                  disabledBackgroundColor: AppColors.orange.withOpacity(0.45),
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () {
                      setState(() {
                        _isRegister = !_isRegister;
                        _message = '';
                      });
                    },
              child: Text(
                _isRegister ? '已有账号，去登录' : '没有账号，去注册',
                style: TextStyle(
                  color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthInput extends StatelessWidget {
  const _AuthInput({
    required this.controller,
    required this.hint,
    required this.icon,
    required this.isDayMode,
    this.obscureText = false,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool isDayMode;
  final bool obscureText;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: isDayMode ? Colors.white.withOpacity(0.66) : Colors.black.withOpacity(0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: isDayMode ? const Color(0xFF8A4A00) : AppColors.green, size: 17),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: obscureText,
              keyboardType: keyboardType,
              cursorColor: AppColors.orange,
              style: TextStyle(
                color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: TextStyle(
                  color: isDayMode ? const Color(0x991A120D) : AppColors.soft,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedInProfile extends StatelessWidget {
  const _SignedInProfile({
    required this.isDayMode,
    required this.nickname,
    required this.phone,
    this.avatarUrl = '',
    this.uploading = false,
    this.onAvatarTap,
    this.expanded = false,
  });

  final bool isDayMode;
  final String nickname;
  final String phone;
  final String avatarUrl;
  final bool uploading;
  final Future<void> Function(BuildContext context)? onAvatarTap;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: 18,
      isDayMode: isDayMode,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: uploading ? null : () => onAvatarTap?.call(context),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, expanded ? 24 : 18, 14, expanded ? 24 : 18),
            child: Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: uploading ? null : () => onAvatarTap?.call(context),
                  child: _Avatar(
                    size: expanded ? 72 : 64,
                    isLoggedIn: true,
                    isDayMode: isDayMode,
                    avatarUrl: avatarUrl,
                    uploading: uploading,
                  ),
                ),
                SizedBox(width: expanded ? 16 : 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDayMode ? Colors.black : Colors.white,
                          fontSize: expanded ? 21 : 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: expanded ? 7 : 5),
                      Text(
                        phone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDayMode ? const Color(0xB21A120D) : AppColors.soft,
                          fontSize: expanded ? 14 : 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        uploading ? '头像上传中...' : '点击头像更换',
                        style: TextStyle(
                          color: isDayMode ? const Color(0x991A120D) : AppColors.soft,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: isDayMode ? const Color(0x991A120D) : AppColors.soft,
                  size: 26,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.size,
    required this.isLoggedIn,
    required this.isDayMode,
    this.avatarUrl = '',
    this.uploading = false,
  });

  final double size;
  final bool isLoggedIn;
  final bool isDayMode;
  final String avatarUrl;
  final bool uploading;

  @override
  Widget build(BuildContext context) {
    final iconColor = isDayMode ? const Color(0xFF6E3D00) : Colors.white;
    final fallbackIcon = Icon(
      isLoggedIn ? Icons.hiking_rounded : Icons.person_rounded,
      size: size * 0.48,
      color: iconColor,
    );
    final url = resolveMediaUrl(avatarUrl);
    Widget inner;
    if (uploading) {
      inner = Center(
        child: SizedBox(
          width: size * 0.36,
          height: size * 0.36,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: iconColor),
        ),
      );
    } else if (url.isNotEmpty) {
      inner = ClipOval(
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Center(child: fallbackIcon),
          loadingBuilder: (context, child, progress) {
            if (progress == null) {
              return child;
            }
            return Center(
              child: SizedBox(
                width: size * 0.3,
                height: size * 0.3,
                child: CircularProgressIndicator(strokeWidth: 2, color: iconColor),
              ),
            );
          },
        ),
      );
    } else {
      inner = fallbackIcon;
    }
    return Stack(
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isLoggedIn
                  ? (isDayMode
                      ? const [Color(0xFFFFE3A6), Color(0xFFFF8A2A)]
                      : const [Color(0xFFFFC15C), Color(0xFFFF3F1F)])
                  : (isDayMode
                      ? const [Color(0xFFFFF8EA), Color(0xFFE6C78E)]
                      : const [Color(0xFF3A3A3A), Color(0xFF111111)]),
            ),
            border: Border.all(
              color: isDayMode ? const Color(0xFFD9A966) : AppColors.line,
              width: 2,
            ),
          ),
          child: inner,
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: size * 0.3,
            height: size * 0.3,
            decoration: BoxDecoration(
              color: AppColors.blue,
              shape: BoxShape.circle,
              border: Border.all(
                color: isDayMode ? const Color(0xFFFFF8EA) : const Color(0xFF171717),
                width: 2,
              ),
            ),
            child: Icon(Icons.edit_rounded, size: size * 0.15, color: const Color(0xFF1A120D)),
          ),
        ),
      ],
    );
  }
}

class _AccountBadge extends StatelessWidget {
  const _AccountBadge();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.green.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.green.withOpacity(0.45)),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          '安全档案已启用',
          style: TextStyle(
            color: AppColors.green,
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: AppColors.blue,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: AppColors.soft,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.isDayMode,
    required this.children,
    this.expanded = false,
  });

  final bool isDayMode;
  final List<Widget> children;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: 18,
      isDayMode: isDayMode,
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, expanded ? 10 : 7, 10, expanded ? 6 : 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final child in children)
              if (child is ProfileActionRow)
                ProfileActionRow(
                  icon: child.icon,
                  title: child.title,
                  color: child.color,
                  expanded: expanded,
                  isDayMode: isDayMode,
                  onTap: child.onTap,
                  trailing: child.trailing,
                )
              else
                child,
          ],
        ),
      ),
    );
  }
}

class ProfileActionRow extends StatelessWidget {
  ProfileActionRow({
    required this.icon,
    required this.title,
    required this.color,
    required this.isDayMode,
    this.expanded = false,
    this.onTap,
    this.trailing,
    super.key,
  });

  final IconData icon;
  final String title;
  final Color color;
  final bool expanded;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    final primaryText = isDayMode ? const Color(0xFF1D140C) : Colors.white;
    final secondaryText = isDayMode ? const Color(0x991D140C) : AppColors.soft;
    final row = Padding(
      padding: EdgeInsets.only(bottom: expanded ? 7 : 3),
      child: SizedBox(
        height: expanded ? 46 : 38,
        child: Row(
          children: [
            Container(
              width: expanded ? 34 : 28,
              height: expanded ? 34 : 28,
              decoration: BoxDecoration(
                color: color.withOpacity(0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.42)),
              ),
              child: Icon(icon, color: color, size: expanded ? 19 : 16),
            ),
            SizedBox(width: expanded ? 12 : 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: primaryText,fontSize: expanded ? 15 : 13, fontWeight: FontWeight.w900),
              ),
            ),
            trailing ?? Icon(Icons.chevron_right_rounded, color: secondaryText),
          ],
        ),
      ),
    );

    if (onTap == null) return row;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: row,
      ),
    );
  }
}

class MessagesPage extends StatefulWidget {
  const MessagesPage({
    required this.isDayMode,
    required this.authToken,
    required this.userId,
    required this.myAvatar,
    required this.isLoggedIn,
    required this.onRequireLogin,
    super.key,
  });

  final bool isDayMode;
  final String authToken;
  final int userId;
  final String myAvatar;
  final bool isLoggedIn;
  final VoidCallback onRequireLogin;

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  final BackendApiService _api = const BackendApiService();
  List<Conversation> _conversations = [];
  bool _loading = true;
  String _error = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && widget.isLoggedIn && widget.authToken.isNotEmpty && !_loading) {
        _load(silent: true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant MessagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authToken != widget.authToken || oldWidget.isLoggedIn != widget.isLoggedIn) {
      _conversations = [];
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!widget.isLoggedIn || widget.authToken.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _conversations = [];
          _error = '';
        });
      }
      return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _error = '';
      });
    }
    try {
      final list = await _api.fetchConversations(widget.authToken);
      if (!mounted) {
        return;
      }
      setState(() {
        _conversations = list;
        _error = '';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      if (!silent || _conversations.isEmpty) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _openChat(Conversation conversation) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatPage(
          conversationId: conversation.id,
          isDayMode: widget.isDayMode,
          authToken: widget.authToken,
          title: conversation.otherName,
          subtitle: '${conversation.helpType}${conversation.helpStatusName.isNotEmpty ? ' · ${conversation.helpStatusName}' : ''}',
          myAvatar: widget.myAvatar,
          otherAvatar: conversation.otherAvatar,
        ),
      ),
    );
    if (mounted) {
      _load(silent: true);
    }
  }

  Future<void> _confirmDelete(Conversation conversation) async {
    final name = conversation.otherName.trim().isEmpty ? '互助伙伴' : conversation.otherName.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1B1B),
        title: const Text('删除对话', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        content: Text(
          '确定删除与「$name」的对话吗？删除后该对话将从你的消息列表中移除，对方不受影响。',
          style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.soft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await _api.deleteConversation(widget.authToken, conversation.id);
      if (!mounted) {
        return;
      }
      setState(() {
        _conversations.removeWhere((item) => item.id == conversation.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('对话已删除')),
      );
      _load(silent: true);
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = widget.isDayMode ? const Color(0xFF1A120D) : Colors.white;
    final secondaryText = widget.isDayMode ? const Color(0xB21A120D) : AppColors.soft;

    if (!widget.isLoggedIn || widget.authToken.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 7, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('消息', style: TextStyle(color: primaryText, fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            Expanded(
              child: Center(
                child: GlassPanel(
                  radius: 18,
                  isDayMode: widget.isDayMode,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.forum_rounded,
                          size: 42,
                          color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '登录后查看互助对话',
                          style: TextStyle(color: primaryText, fontSize: 16, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '响应附近求助或发布求助后，对话会出现在这里',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: secondaryText,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: widget.onRequireLogin,
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: const Text('去登录', style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      color: AppColors.orange,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 7, 14, 14),
        children: [
          Row(
            children: [
              Text('消息', style: TextStyle(color: primaryText, fontSize: 24, fontWeight: FontWeight.w900)),
              const SizedBox(width: 8),
              Text('互助对话 · 长按可删除', style: TextStyle(color: secondaryText, fontSize: 12, fontWeight: FontWeight.w700)),
              const Spacer(),
              SignalTag(isDayMode: widget.isDayMode),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading && _conversations.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error.isNotEmpty && _conversations.isEmpty)
            GlassPanel(
              radius: 16,
              isDayMode: widget.isDayMode,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      _error,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.orange, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    TextButton(onPressed: () => _load(), child: const Text('重试')),
                  ],
                ),
              ),
            )
          else if (_conversations.isEmpty)
            GlassPanel(
              radius: 16,
              isDayMode: widget.isDayMode,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
                child: Column(
                  children: [
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 38,
                      color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '还没有互助对话',
                      style: TextStyle(color: primaryText, fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '在「求助」页响应附近求助，或发布求助等待伙伴响应',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            GlassPanel(
              radius: 16,
              isDayMode: widget.isDayMode,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  children: [
                    for (var index = 0; index < _conversations.length; index++) ...[
                      _ConversationRow(
                        conversation: _conversations[index],
                        isDayMode: widget.isDayMode,
                        onTap: () => _openChat(_conversations[index]),
                        onLongPress: () => _confirmDelete(_conversations[index]),
                      ),
                      if (index != _conversations.length - 1)
                        Divider(
                          height: 1,
                          color: widget.isDayMode ? const Color(0x33D9A966) : Colors.white.withOpacity(0.08),
                        ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    required this.conversation,
    required this.isDayMode,
    required this.onTap,
    required this.onLongPress,
  });

  final Conversation conversation;
  final bool isDayMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final primaryText = isDayMode ? const Color(0xFF1A120D) : Colors.white;
    final secondaryText = isDayMode ? const Color(0xB21A120D) : AppColors.soft;
    final title = conversation.otherName.trim().isEmpty ? '互助伙伴' : conversation.otherName.trim();
    final time = formatChatTime(conversation.lastMessageTime ?? conversation.createTime);
    final preview = (conversation.lastMessage != null && conversation.lastMessage!.trim().isNotEmpty)
        ? conversation.lastMessage!.trim()
        : '对话已建立，打个招呼吧';
    final unread = conversation.unreadCount;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Row(
            children: [
              UserAvatar(
                size: 40,
                avatarUrl: conversation.otherAvatar,
                isDayMode: isDayMode,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: primaryText, fontSize: 13, fontWeight: FontWeight.w900),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.blue.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.blue.withOpacity(0.4)),
                          ),
                          child: Text(
                            conversation.helpType,
                            style: TextStyle(
                              color: isDayMode ? const Color(0xFF8A4A00) : AppColors.blue,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (time.isNotEmpty)
                          Text(
                            time,
                            style: TextStyle(color: secondaryText, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: unread > 0 ? primaryText : secondaryText,
                              fontSize: 11,
                              fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                        ),
                        if (unread > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            constraints: const BoxConstraints(minWidth: 18),
                            height: 18,
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.orange,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              unread > 99 ? '99+' : '$unread',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ],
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
}

class ChatPage extends StatefulWidget {
  const ChatPage({
    required this.conversationId,
    required this.isDayMode,
    required this.authToken,
    required this.title,
    required this.subtitle,
    this.myAvatar = '',
    this.otherAvatar = '',
    super.key,
  });

  final int conversationId;
  final bool isDayMode;
  final String authToken;
  final String title;
  final String subtitle;
  final String myAvatar;
  final String otherAvatar;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final BackendApiService _api = const BackendApiService();
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];
  bool _loading = true;
  bool _sending = false;
  String _error = '';
  int? _lastId;
  Timer? _pollTimer;
  XFile? _selectedImage;
  Uint8List? _selectedImageBytes;

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) => _pollNewMessages());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) {
        return;
      }
      final target = _scrollController.position.maxScrollExtent;
      if (animate) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(target);
      }
    });
  }

  Future<void> _loadMessages() async {
    try {
      final list = await _api.fetchMessages(widget.authToken, widget.conversationId);
      if (!mounted) {
        return;
      }
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
        _lastId = list.isEmpty ? null : list.last.id;
        _loading = false;
        _error = '';
      });
      _scrollToBottom(animate: false);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _pollNewMessages() async {
    if (!mounted || _loading || _sending) {
      return;
    }
    try {
      final list = await _api.fetchMessages(
        widget.authToken,
        widget.conversationId,
        afterId: _lastId,
      );
      if (!mounted || list.isEmpty) {
        return;
      }
      final existing = _messages.map((item) => item.id).toSet();
      final fresh = list.where((item) => !existing.contains(item.id)).toList();
      if (fresh.isEmpty) {
        return;
      }
      setState(() {
        _messages.addAll(fresh);
        _lastId = fresh.last.id;
      });
      _scrollToBottom();
    } catch (_) {
      // 轮询失败时静默忽略，下一轮继续尝试
    }
  }

  Future<void> _pickImage() async {
    if (_sending) {
      return;
    }
    final image = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    if (image == null || !mounted) {
      return;
    }
    final bytes = await image.readAsBytes();
    if (!mounted) {
      return;
    }
    setState(() {
      _selectedImage = image;
      _selectedImageBytes = bytes;
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    final image = _selectedImage;
    if ((text.isEmpty && image == null) || _sending) {
      return;
    }
    setState(() => _sending = true);
    try {
      late ChatMessage message;
      if (image != null) {
        message = await _api.sendChatImage(
          widget.authToken,
          widget.conversationId,
          image,
          text,
        );
      } else {
        message = await _api.sendChatMessage(
          widget.authToken,
          widget.conversationId,
          text,
        );
      }
      if (!mounted) {
        return;
      }
      _controller.clear();
      setState(() {
        _selectedImage = null;
        _selectedImageBytes = null;
      });
      if (!_messages.any((item) => item.id == message.id)) {
        setState(() {
          _messages.add(message);
          _lastId = message.id;
        });
      }
      _scrollToBottom();
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = widget.isDayMode ? const Color(0xFF1A120D) : Colors.white;
    final secondaryText = widget.isDayMode ? const Color(0xB21A120D) : AppColors.soft;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(child: MountainBackground(isDayMode: widget.isDayMode)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      _RoundIconButton(
                        icon: Icons.arrow_back_rounded,
                        isDayMode: widget.isDayMode,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 8),
                      UserAvatar(
                        size: 34,
                        avatarUrl: widget.otherAvatar,
                        isDayMode: widget.isDayMode,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title.trim().isEmpty ? '互助对话' : widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: primaryText, fontSize: 18, fontWeight: FontWeight.w900),
                            ),
                            if (widget.subtitle.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: secondaryText, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SignalTag(isDayMode: widget.isDayMode),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GlassPanel(
                      radius: 16,
                      isDayMode: widget.isDayMode,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(9, 9, 9, 8),
                        child: Column(
                          children: [
                            Expanded(child: _buildMessageList(primaryText, secondaryText)),
                            const SizedBox(height: 4),
                            _buildInputBar(primaryText, secondaryText),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList(Color primaryText, Color secondaryText) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error.isNotEmpty && _messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.orange, fontSize: 12, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = '';
                });
                _loadMessages();
              },
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 38,
                color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
              ),
              const SizedBox(height: 10),
              Text(
                '对话已建立',
                style: TextStyle(color: primaryText, fontSize: 15, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 5),
              Text(
                '发条消息告诉对方你的位置或现场情况',
                textAlign: TextAlign.center,
                style: TextStyle(color: secondaryText, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 2),
      itemCount: _messages.length,
      itemBuilder: (context, index) => _ChatBubble(
        message: _messages[index],
        isDayMode: widget.isDayMode,
        myAvatar: widget.myAvatar,
        otherAvatar: widget.otherAvatar,
      ),
    );
  }

  Widget _buildInputBar(Color primaryText, Color secondaryText) {
    final hasImage = _selectedImage != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 5, 6),
      decoration: BoxDecoration(
        color: widget.isDayMode ? Colors.white.withOpacity(0.72) : Colors.black.withOpacity(0.22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: widget.isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasImage) ...[
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _selectedImageBytes != null
                      ? Image.memory(
                          _selectedImageBytes!,
                          width: 42,
                          height: 42,
                          fit: BoxFit.cover,
                        )
                      : Container(
                          width: 42,
                          height: 42,
                          color: Colors.black26,
                          child: const Icon(Icons.image_rounded, size: 18),
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '已选择图片，可在输入框补充说明',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: secondaryText, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
                GestureDetector(
                  onTap: _sending
                      ? null
                      : () => setState(() {
                            _selectedImage = null;
                            _selectedImageBytes = null;
                          }),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 18, color: secondaryText),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              GestureDetector(
                onTap: _sending ? null : _pickImage,
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: Icon(
                    Icons.add_photo_alternate_rounded,
                    color: widget.isDayMode ? const Color(0xFF8A4A00) : AppColors.green,
                    size: 21,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  enabled: !_sending,
                  maxLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  cursorColor: AppColors.orange,
                  style: TextStyle(color: primaryText, fontSize: 12, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: InputBorder.none,
                    hintText: hasImage ? '补充图片说明（可选）...' : '输入消息...',
                    hintStyle: TextStyle(color: secondaryText, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              GestureDetector(
                onTap: _sending ? null : _send,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _sending ? AppColors.orange.withOpacity(0.5) : AppColors.orange,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _sending ? Icons.hourglass_top_rounded : Icons.arrow_upward_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.isDayMode,
    required this.myAvatar,
    required this.otherAvatar,
  });

  final ChatMessage message;
  final bool isDayMode;
  final String myAvatar;
  final String otherAvatar;

  void _openImage(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(10),
        child: GestureDetector(
          onTap: () => Navigator.pop(dialogContext),
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4,
            child: Image.network(
              url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.broken_image_rounded,
                color: Colors.white70,
                size: 48,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mine = message.mine;
    final bubbleColor = mine
        ? AppColors.orange
        : (isDayMode ? const Color(0xFFFFEED1) : Colors.white.withOpacity(0.08));
    final textColor = mine ? Colors.white : (isDayMode ? const Color(0xFF1A120D) : Colors.white);
    final secondaryText = isDayMode ? const Color(0xB21A120D) : AppColors.soft;
    final time = formatChatTime(message.createTime, short: true);
    final imageUrl = resolveMediaUrl(message.imageUrl ?? '');
    final hasText = message.content.trim().isNotEmpty;

    final bubble = Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 225),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(mine ? 14 : 4),
              bottomRight: Radius.circular(mine ? 4 : 14),
            ),
            border: mine
                ? null
                : Border.all(color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.1)),
          ),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (imageUrl.isNotEmpty)
                GestureDetector(
                  onTap: () => _openImage(context, imageUrl),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      imageUrl,
                      width: 170,
                      height: 170,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) {
                          return child;
                        }
                        return Container(
                          width: 170,
                          height: 170,
                          color: Colors.black26,
                          child: const Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                            ),
                          ),
                        );
                      },
                      errorBuilder: (_, __, ___) => Container(
                        width: 170,
                        height: 120,
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.broken_image_rounded, color: Colors.white70),
                            SizedBox(height: 4),
                            Text('图片加载失败', style: TextStyle(color: Colors.white70, fontSize: 10)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (imageUrl.isNotEmpty && hasText) const SizedBox(height: 6),
              if (hasText)
                Text(
                  message.content,
                  style: TextStyle(color: textColor, fontSize: 12, height: 1.38, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ),
        if (time.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 3, right: 3),
            child: Text(
              time,
              style: TextStyle(color: secondaryText, fontSize: 9, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );

    final avatar = UserAvatar(
      size: 26,
      avatarUrl: mine ? myAvatar : otherAvatar,
      isDayMode: isDayMode,
      fallbackIcon: mine ? Icons.person_rounded : Icons.support_agent_rounded,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 2),
      child: Row(
        mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: mine
            ? [
                Flexible(child: bubble),
                const SizedBox(width: 6),
                avatar,
              ]
            : [
                avatar,
                const SizedBox(width: 6),
                Flexible(child: bubble),
              ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.isDayMode,
    required this.onTap,
    this.size = 36,
  });

  final IconData icon;
  final bool isDayMode;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isDayMode ? Colors.white.withOpacity(0.8) : Colors.white.withOpacity(0.08),
            border: Border.all(
              color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.16),
            ),
          ),
          child: Icon(
            icon,
            size: size * 0.5,
            color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
          ),
        ),
      ),
    );
  }
}

class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({
    required this.icon,
    required this.title,
    required this.message,
    required this.isDayMode,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(38),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: AppColors.blue, size: 58),
            const SizedBox(height: 18),
            Text(
              title,
              style: TextStyle(
                color: isDayMode ? const Color(0xFF1A120D) : Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.soft, fontSize: 15, height: 1.55),
            ),
          ],
        ),
      ),
    );
  }
}

class BottomNavigation extends StatelessWidget {
  const BottomNavigation({
    required this.selectedTab,
    required this.onChanged,
    required this.isDayMode,
    super.key,
  });

  final AppTab selectedTab;
  final ValueChanged<AppTab> onChanged;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    final barColor = isDayMode ? const Color(0xF7FFF8EC) : const Color(0xEE120B08);
    final borderColor = isDayMode ? const Color(0xCCD8B06E) : Colors.white.withOpacity(0.14);

    return Material(
      color: barColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: barColor,
          border: Border(top: BorderSide(color: borderColor)),
        ),
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (final tab in AppTab.values)
                Expanded(
                  child: _NavItem(
                    tab: tab,
                    selected: selectedTab == tab,
                    isDayMode: isDayMode,
                    onTap: () => onChanged(tab),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.isDayMode,
    required this.onTap,
  });

  final AppTab tab;
  final bool selected;
  final bool isDayMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = isDayMode ? const Color(0xFF8A4A00) : AppColors.green;
    final inactiveColor = isDayMode ? const Color(0xFF9B8062) : Colors.white.withOpacity(0.46);
    final selectedBg = isDayMode ? const Color(0xFFFFE7B8) : AppColors.green.withOpacity(0.14);

    return Tooltip(
      message: tab.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          height: 48,
          margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? selectedBg : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(tab.icon, size: 20, color: selected ? activeColor : inactiveColor),
              const SizedBox(height: 3),
              Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? activeColor : inactiveColor,
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NearbyMapView extends StatelessWidget {
  const NearbyMapView({
    required this.isDayMode,
    required this.userPoint,
    required this.requests,
    this.interactive = true,
    this.mapController,
    this.onMapReady,
    this.onMarkerTap,
    this.selectedId,
    super.key,
  });

  final bool isDayMode;
  final GeoPoint userPoint;
  final List<HelpRequest> requests;
  final bool interactive;
  final MapController? mapController;
  final VoidCallback? onMapReady;
  final ValueChanged<HelpRequest>? onMarkerTap;
  final int? selectedId;

  @override
  Widget build(BuildContext context) {
    final userLatLng = wgs84ToGcj02(userPoint.latitude, userPoint.longitude);
    return FlutterMap(
      mapController: mapController,
      options: MapOptions(
        initialCenter: userLatLng,
        initialZoom: 14.2,
        minZoom: 4,
        maxZoom: 18,
        backgroundColor: isDayMode ? const Color(0xFFE8E3DA) : const Color(0xFF12161C),
        interactionOptions: InteractionOptions(
          flags: interactive ? (InteractiveFlag.all & ~InteractiveFlag.rotate) : InteractiveFlag.none,
        ),
        onMapReady: onMapReady,
      ),
      children: [
        TileLayer(
          // 高德地图瓦片（无需 API Key，国内可直连）
          urlTemplate: 'https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x={x}&y={y}&z={z}',
          subdomains: const ['1', '2', '3', '4'],
          userAgentPackageName: 'org.wl.outdoor.swift_xing_zhi',
          maxNativeZoom: 17,
          tileBuilder: isDayMode
              ? null
              : (context, tileWidget, tile) => ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      -0.170, -0.572, -0.058, 0, 224,
                      -0.170, -0.572, -0.058, 0, 224,
                      -0.170, -0.572, -0.058, 0, 224,
                      0, 0, 0, 1, 0,
                    ]),
                    child: tileWidget,
                  ),
        ),
        CircleLayer(
          circles: [
            CircleMarker(
              point: userLatLng,
              radius: 3000,
              useRadiusInMeter: true,
              color: AppColors.blue.withOpacity(0.10),
              borderColor: AppColors.blue.withOpacity(0.55),
              borderStrokeWidth: 1.4,
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: userLatLng,
              width: 44,
              height: 44,
              child: const _UserLocationMarker(),
            ),
            for (final request in requests)
              Marker(
                point: wgs84ToGcj02(request.latitude, request.longitude),
                width: 44,
                height: 44,
                child: GestureDetector(
                  onTap: onMarkerTap == null ? null : () => onMarkerTap!(request),
                  child: _HelpMapMarker(
                    request: request,
                    selected: selectedId == request.id,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _UserLocationMarker extends StatelessWidget {
  const _UserLocationMarker();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: const Color(0xFF2F80ED),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 16),
      ),
    );
  }
}

class _HelpMapMarker extends StatelessWidget {
  const _HelpMapMarker({required this.request, required this.selected});

  final HelpRequest request;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = request.color;
    final IconData icon = request.emergencyLevel >= 3
        ? Icons.sos_rounded
        : (request.emergencyLevel == 2 ? Icons.route_rounded : Icons.water_drop_rounded);
    return Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: selected ? 42 : 36,
        height: selected ? 42 : 36,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? Colors.white : Colors.white.withOpacity(0.85),
            width: selected ? 3 : 2,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.5),
              blurRadius: selected ? 12 : 6,
              spreadRadius: selected ? 2 : 0,
            ),
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: selected ? 21 : 18),
      ),
    );
  }
}

class _MapFloatingButton extends StatelessWidget {
  const _MapFloatingButton({required this.icon, required this.onTap, this.tooltip = ''});

  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.black.withOpacity(0.66),
      shape: const CircleBorder(),
      elevation: 3,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
    return tooltip.isEmpty ? button : Tooltip(message: tooltip, child: button);
  }
}

class _RequestSheet extends StatelessWidget {
  const _RequestSheet({
    required this.request,
    required this.isDayMode,
    required this.canRespond,
  });

  final HelpRequest request;
  final bool isDayMode;
  final bool canRespond;

  @override
  Widget build(BuildContext context) {
    final background = isDayMode ? const Color(0xFFFFFBF4) : const Color(0xFF17191C);
    final primaryText = isDayMode ? const Color(0xFF1A120D) : Colors.white;
    final secondaryText = isDayMode ? const Color(0x991A120D) : AppColors.soft;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.12),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: secondaryText.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: request.color.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: request.color.withOpacity(0.45)),
                  ),
                  child: Icon(Icons.sos_rounded, color: request.color, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: primaryText, fontSize: 17, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${request.requesterName} · ${request.distanceText}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: secondaryText, fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: request.color.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: request.color.withOpacity(0.45)),
                      ),
                      child: Text(
                        request.emergencyLevel >= 3 ? '紧急' : (request.emergencyLevel == 2 ? '较急' : '一般'),
                        style: TextStyle(color: request.color, fontSize: 10, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatChatTime(request.createTime),
                      style: TextStyle(color: secondaryText, fontSize: 10, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: isDayMode ? Colors.white : Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDayMode ? const Color(0x33D9A966) : Colors.white.withOpacity(0.08),
                ),
              ),
              child: Text(
                request.summary,
                style: TextStyle(color: primaryText, fontSize: 13, height: 1.5, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.location_on_rounded, color: AppColors.blue, size: 16),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${request.latitude.toStringAsFixed(4)}, ${request.longitude.toStringAsFixed(4)} · 发布位置',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: secondaryText, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: primaryText,
                        side: BorderSide(
                          color: isDayMode ? const Color(0x66D9A966) : Colors.white.withOpacity(0.24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('关闭', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 42,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.orange,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: canRespond ? () => Navigator.pop(context, true) : null,
                      icon: const Icon(Icons.handshake_rounded, size: 18),
                      label: const Text('响应并开始对话', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MapPage extends StatefulWidget {
  const MapPage({
    required this.isDayMode,
    required this.authToken,
    this.myAvatar = '',
    required this.initialLocation,
    required this.onLocationChanged,
    super.key,
  });

  final bool isDayMode;
  final String authToken;
  final String myAvatar;
  final LocationResult initialLocation;
  final ValueChanged<LocationResult> onLocationChanged;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final MapController _mapController = MapController();
  final BackendApiService _api = const BackendApiService();
  late LocationResult _location;
  List<HelpRequest> _requests = [];
  bool _loading = true;
  bool _locating = false;
  bool _mapReady = false;
  bool _fittedOnce = false;
  String _error = '';
  int? _selectedId;
  int? _respondingId;

  @override
  void initState() {
    super.initState();
    _location = widget.initialLocation;
    _loadNearby();
  }

  Future<void> _loadNearby({bool fit = true}) async {
    if (widget.authToken.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _requests = [];
          _error = '请先登录后查看附近求助';
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final list = await _api.fetchNearbyHelp(
        token: widget.authToken,
        latitude: _location.point.latitude,
        longitude: _location.point.longitude,
        radius: 3,
        size: 50,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _requests = list;
        _loading = false;
        _error = '';
      });
      if (fit) {
        _fitAll();
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _onMapReady() {
    _mapReady = true;
    if (!_fittedOnce) {
      _fitAll();
    }
  }

  void _fitAll() {
    if (!_mapReady) {
      return;
    }
    final userLatLng = wgs84ToGcj02(_location.point.latitude, _location.point.longitude);
    final coordinates = <LatLng>[
      userLatLng,
      ..._requests.map((request) => wgs84ToGcj02(request.latitude, request.longitude)),
    ];
    if (coordinates.length == 1) {
      _mapController.move(userLatLng, 14.2);
    } else {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: coordinates,
          padding: const EdgeInsets.fromLTRB(46, 66, 46, 124),
          maxZoom: 15.5,
        ),
      );
    }
    _fittedOnce = true;
  }

  Future<void> _locate() async {
    if (_locating) {
      return;
    }
    setState(() => _locating = true);
    try {
      final result = await LocationService.current();
      if (!mounted) {
        return;
      }
      setState(() {
        _location = result;
        _fittedOnce = false;
      });
      widget.onLocationChanged(result);
      if (result.message.isNotEmpty) {
        _showMessage(result.message);
      }
      await _loadNearby();
      if (mounted && _mapReady) {
        _mapController.move(wgs84ToGcj02(result.point.latitude, result.point.longitude), 14.5);
      }
    } finally {
      if (mounted) {
        setState(() => _locating = false);
      }
    }
  }

  Future<void> _showRequestSheet(HelpRequest request) async {
    if (_respondingId != null) {
      return;
    }
    setState(() => _selectedId = request.id);
    final action = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _RequestSheet(
        request: request,
        isDayMode: widget.isDayMode,
        canRespond: widget.authToken.isNotEmpty,
      ),
    );
    if (!mounted) {
      return;
    }
    if (action == true) {
      await _respond(request);
    } else {
      setState(() => _selectedId = null);
    }
  }

  Future<void> _respond(HelpRequest request) async {
    if (_respondingId != null) {
      return;
    }
    if (widget.authToken.isEmpty) {
      _showMessage('请先登录后再响应求助');
      return;
    }
    setState(() => _respondingId = request.id);
    try {
      final conversation = await _api.respondHelp(request.id, widget.authToken);
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: conversation.id,
            isDayMode: widget.isDayMode,
            authToken: widget.authToken,
            title: request.requesterName,
            subtitle: '${request.title} · ${request.distanceText}',
            myAvatar: widget.myAvatar,
            otherAvatar: request.requesterAvatar,
          ),
        ),
      );
      if (mounted) {
        _loadNearby(fit: false);
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      _showMessage(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _respondingId = null;
          _selectedId = null;
        });
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = widget.isDayMode ? const Color(0xFF1A120D) : Colors.white;
    final secondaryText = widget.isDayMode ? const Color(0xB21A120D) : AppColors.soft;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(child: MountainBackground(isDayMode: widget.isDayMode)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      _RoundIconButton(
                        icon: Icons.arrow_back_rounded,
                        isDayMode: widget.isDayMode,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '附近地图',
                              style: TextStyle(color: primaryText, fontSize: 20, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _loading
                                  ? '正在加载附近求助...'
                                  : (_error.isNotEmpty
                                      ? '附近求助加载失败'
                                      : '3 公里内 ${_requests.length} 条待响应求助'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: secondaryText, fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      _RoundIconButton(
                        icon: Icons.refresh_rounded,
                        isDayMode: widget.isDayMode,
                        onTap: () => _loadNearby(),
                      ),
                      const SizedBox(width: 6),
                      _RoundIconButton(
                        icon: _locating ? Icons.sync_rounded : Icons.my_location_rounded,
                        isDayMode: widget.isDayMode,
                        onTap: _locating ? () {} : _locate,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GlassPanel(
                      radius: 18,
                      isDayMode: widget.isDayMode,
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: NearbyMapView(
                                  isDayMode: widget.isDayMode,
                                  userPoint: _location.point,
                                  requests: _requests,
                                  mapController: _mapController,
                                  onMapReady: _onMapReady,
                                  selectedId: _selectedId,
                                  onMarkerTap: _showRequestSheet,
                                ),
                              ),
                              Positioned(
                                left: 8,
                                top: 8,
                                child: _MapTag(
                                  icon: Icons.my_location_rounded,
                                  label: _location.isReal
                                      ? '当前位置 · ${_location.point.coordText}'
                                      : '默认位置 · 四姑娘山镇',
                                  isDayMode: widget.isDayMode,
                                ),
                              ),
                              const Positioned(right: 8, bottom: 8, child: _MapAttribution()),
                              if (_loading)
                                Positioned(
                                  top: 46,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.62),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                          ),
                                          SizedBox(width: 8),
                                          Text(
                                            '正在加载附近求助...',
                                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (!_loading && _error.isNotEmpty)
                                Positioned(
                                  left: 8,
                                  right: 8,
                                  top: 44,
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.72),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppColors.orange.withOpacity(0.5)),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _error,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () => _loadNearby(),
                                          child: const Text('重试'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (!_loading && _error.isEmpty && _requests.isEmpty && widget.authToken.isNotEmpty)
                                Positioned(
                                  left: 10,
                                  right: 10,
                                  bottom: 36,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.7),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.explore_off_rounded, color: AppColors.green, size: 18),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '3 公里内暂无待响应求助，可回到求助页发布需求',
                                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Positioned(
                                right: 8,
                                bottom: 36,
                                child: Column(
                                  children: [
                                    _MapFloatingButton(
                                      icon: Icons.fit_screen_rounded,
                                      tooltip: '查看全部',
                                      onTap: _fitAll,
                                    ),
                                    const SizedBox(height: 8),
                                    _MapFloatingButton(
                                      icon: _locating ? Icons.sync_rounded : Icons.my_location_rounded,
                                      tooltip: '重新定位',
                                      onTap: _locating ? null : _locate,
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    required this.child,
    this.radius = 16,
    this.isDayMode = false,
    super.key,
  });

  final Widget child;
  final double radius;
  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDayMode ? const Color(0xEFFFF7E8) : AppColors.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: isDayMode ? const Color(0xB8D9A966) : AppColors.line),
        boxShadow: [
          BoxShadow(
            color: isDayMode
                ? const Color(0xFF6B3D08).withOpacity(0.14)
                : Colors.black.withOpacity(0.26),
            blurRadius: isDayMode ? 22 : 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: isDayMode
            ? IconTheme.merge(
                data: const IconThemeData(color: Color(0xFF1A120D)),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Color(0xFF1A120D)),
                  child: child,
                ),
              )
            : child,
      ),
    );
  }
}

class RadarBadge extends StatelessWidget {
  const RadarBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: RadarBadgePainter());
  }
}

class AidPin extends StatelessWidget {
  const AidPin({
    required this.distance,
    this.left,
    this.right,
    this.top,
    this.bottom,
    super.key,
  });

  final String distance;
  final double? left;
  final double? right;
  final double? top;
  final double? bottom;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.account_circle_rounded, color: AppColors.green, size: 30),
          Text(distance, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class MapGrid extends StatelessWidget {
  const MapGrid({this.isDayMode = false, super.key});

  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: MapGridPainter(isDayMode: isDayMode));
  }
}

class AgentAvatar extends StatelessWidget {
  const AgentAvatar({this.size = 58, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [Colors.white, AppColors.blue, Color(0x52FF3F1F)],
          stops: [0.0, 0.48, 1.0],
        ),
      ),
      child: Icon(Icons.auto_awesome_rounded, color: Colors.white, size: size * 0.48),
    );
  }
}

class MountainBackground extends StatelessWidget {
  const MountainBackground({this.isDayMode = false, super.key});

  final bool isDayMode;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDayMode
              ? const [Color(0xFFF6F1E9), Color(0xFFD9D0C6), Color(0xFF938B82)]
              : const [Color(0xFF050505), Color(0xFF171717), Color(0xFF3A3A3A)],
        ),
      ),
      child: CustomPaint(painter: MountainBackgroundPainter(isDayMode: isDayMode)),
    );
  }
}

class MountainBackgroundPainter extends CustomPainter {
  const MountainBackgroundPainter({required this.isDayMode});

  final bool isDayMode;

  @override
  void paint(Canvas canvas, Size size) {
    final sunGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.72, -0.82),
        radius: 0.92,
        colors: isDayMode
            ? [
                const Color(0xFFFFF1D2).withOpacity(0.82),
                const Color(0xFFFFC46D).withOpacity(0.28),
                Colors.transparent,
              ]
            : [
                const Color(0xFFE6E6E6).withOpacity(0.18),
                const Color(0xFF8A8A8A).withOpacity(0.12),
                Colors.transparent,
              ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sunGlow);

    final heatGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.68, 0.22),
        radius: 0.78,
        colors: isDayMode
            ? [
                const Color(0xFFFF8A2A).withOpacity(0.18),
                const Color(0xFFFFD36A).withOpacity(0.14),
                Colors.transparent,
              ]
            : [
                const Color(0xFFFF3F1F).withOpacity(0.18),
                const Color(0xFFFFA12B).withOpacity(0.08),
                Colors.transparent,
              ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, heatGlow);

    final mountainPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDayMode
            ? [Color(0xA6F6E8D2), Color(0x666C5547)]
            : [Color(0x663A3A3A), Color(0xCC000000)],
      ).createShader(Offset.zero & size);

    final back = Path()
      ..moveTo(0, size.height * 0.62)
      ..lineTo(size.width * 0.22, size.height * 0.46)
      ..lineTo(size.width * 0.38, size.height * 0.58)
      ..lineTo(size.width * 0.57, size.height * 0.36)
      ..lineTo(size.width * 0.78, size.height * 0.61)
      ..lineTo(size.width, size.height * 0.43)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(back, mountainPaint);

    final frontPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDayMode
            ? [Color(0xFFBBAA96), Color(0xCC4F433A)]
            : [Color(0xFF2B2B2B), Color(0xF4000000)],
      ).createShader(Offset.zero & size);

    final front = Path()
      ..moveTo(0, size.height * 0.78)
      ..lineTo(size.width * 0.2, size.height * 0.68)
      ..lineTo(size.width * 0.5, size.height * 0.76)
      ..lineTo(size.width * 0.7, size.height * 0.62)
      ..lineTo(size.width, size.height * 0.72)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(front, frontPaint);

    _drawContours(canvas, size);
    _drawNetwork(canvas, size);

    final overlay = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDayMode
            ? [Color(0x00FFFFFF), Color(0x4A2A170B)]
            : [Color(0x1F000000), Color(0x8A000000)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, overlay);
  }

  void _drawContours(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (var index = 0; index < 8; index++) {
      final y = index * 58.0;
      final inset = index * 32.0;
      final path = Path()
        ..moveTo(-40 + inset, y)
        ..cubicTo(size.width * 0.26, y - 70, size.width * 0.62, y + 108, size.width + 80, y + 34);
      canvas.drawPath(path, paint);
    }
  }

  void _drawNetwork(Canvas canvas, Size size) {
    final points = [
      const Offset(0.72, 0.12),
      const Offset(0.84, 0.08),
      const Offset(0.92, 0.16),
      const Offset(0.78, 0.22),
      const Offset(0.88, 0.28),
      const Offset(0.96, 0.24),
      const Offset(0.10, 0.66),
      const Offset(0.18, 0.74),
      const Offset(0.04, 0.82),
    ];

    final linePaint = Paint()
      ..color = AppColors.blue.withOpacity(0.28)
      ..strokeWidth = 1;
    final dotPaint = Paint()..color = Colors.white.withOpacity(0.85);
    final ringPaint = Paint()
      ..color = Colors.white.withOpacity(0.32)
      ..style = PaintingStyle.stroke;

    for (var index = 0; index < points.length; index++) {
      final start = Offset(points[index].dx * size.width, points[index].dy * size.height);
      for (var next = index + 1; next < math.min(points.length, index + 3); next++) {
        final end = Offset(points[next].dx * size.width, points[next].dy * size.height);
        canvas.drawLine(start, end, linePaint);
      }
    }

    for (final point in points) {
      final center = Offset(point.dx * size.width, point.dy * size.height);
      canvas.drawCircle(center, 3, dotPaint);
      canvas.drawCircle(center, 12, ringPaint);
    }
  }

  @override
  bool shouldRepaint(covariant MountainBackgroundPainter oldDelegate) {
    return oldDelegate.isDayMode != isDayMode;
  }
}

class MiniMountainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xB8B8B8B8), Color(0x665A5A5A)],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);

    final peak = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width * 0.23, size.height * 0.48)
      ..lineTo(size.width * 0.4, size.height * 0.78)
      ..lineTo(size.width * 0.62, size.height * 0.2)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(peak, Paint()..color = Colors.white.withOpacity(0.7));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class RadarBadgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final fill = Paint()..color = AppColors.green.withOpacity(0.14);
    canvas.drawCircle(center, size.shortestSide / 2, fill);
    RadarRingsPainter(AppColors.green).paint(canvas, size);
    final line = Paint()
      ..color = AppColors.green.withOpacity(0.82)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(center.dx, 8), Offset(center.dx, size.height - 8), line);
    canvas.drawLine(Offset(8, center.dy), Offset(size.width - 8, center.dy), line);
    canvas.drawCircle(center, 5, Paint()..color = AppColors.green);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class RadarRingsPainter extends CustomPainter {
  const RadarRingsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2;
    final ring = Paint()
      ..color = color.withOpacity(0.28)
      ..style = PaintingStyle.stroke;
    for (var index = 1; index < 5; index++) {
      canvas.drawCircle(center, maxRadius * index / 4, ring);
    }

    final sweep = Paint()
      ..color = color.withOpacity(0.36)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: maxRadius * 0.78),
      -0.7,
      0.9,
      false,
      sweep,
    );
  }

  @override
  bool shouldRepaint(covariant RadarRingsPainter oldDelegate) => oldDelegate.color != color;
}

class MapGridPainter extends CustomPainter {
  const MapGridPainter({required this.isDayMode});

  final bool isDayMode;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = isDayMode ? const Color(0xFFFFF3DE) : const Color(0xFF0A0A0A),
    );

    final gridPaint = Paint()
      ..color = isDayMode ? const Color(0x33A45D09) : const Color(0x22FFD7A1)
      ..strokeWidth = 1;
    for (var x = 0.0; x <= size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = 0.0; y <= size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.blue.withOpacity(isDayMode ? 0.18 : 0.32),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);

    final roadPaint = Paint()
      ..color = AppColors.blue.withOpacity(isDayMode ? 0.34 : 0.22)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final road = Path()
      ..moveTo(20, size.height * 0.7)
      ..cubicTo(size.width * 0.32, size.height * 0.54, size.width * 0.64, size.height * 0.82, size.width - 10, size.height * 0.28)
      ..moveTo(size.width * 0.18, 10)
      ..cubicTo(size.width * 0.28, size.height * 0.28, size.width * 0.88, size.height * 0.42, size.width * 0.74, size.height - 20);
    canvas.drawPath(road, roadPaint);
  }

  @override
  bool shouldRepaint(covariant MapGridPainter oldDelegate) {
    return oldDelegate.isDayMode != isDayMode;
  }
}

class NetworkOrbPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final nodes = [
      const Offset(0.5, 0.16),
      const Offset(0.24, 0.32),
      const Offset(0.72, 0.34),
      const Offset(0.16, 0.62),
      const Offset(0.46, 0.52),
      const Offset(0.82, 0.64),
      const Offset(0.32, 0.82),
      const Offset(0.64, 0.84),
    ];

    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.42;
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [AppColors.blue.withOpacity(0.22), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AppColors.blue.withOpacity(0.32)
        ..style = PaintingStyle.stroke,
    );

    final linePaint = Paint()
      ..color = AppColors.blue.withOpacity(0.44)
      ..strokeWidth = 1;
    for (var index = 0; index < nodes.length; index++) {
      final start = Offset(nodes[index].dx * size.width, nodes[index].dy * size.height);
      for (var next = index + 1; next < nodes.length; next++) {
        if ((index + next).isEven) {
          final end = Offset(nodes[next].dx * size.width, nodes[next].dy * size.height);
          canvas.drawLine(start, end, linePaint);
        }
      }
    }

    for (final node in nodes) {
      final point = Offset(node.dx * size.width, node.dy * size.height);
      canvas.drawCircle(point, 4, Paint()..color = Colors.white);
      canvas.drawCircle(point, 2, Paint()..color = AppColors.blue);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
