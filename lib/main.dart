// lib/main.dart
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:trabcdefg/constants.dart';
import 'package:trabcdefg/l10n/timeago_my.dart';
import 'package:trabcdefg/models/report_summary_hive.dart';
import 'package:trabcdefg/models/route_positions_hive.dart';
import 'package:trabcdefg/providers/map_style_provider.dart';
import 'package:trabcdefg/providers/settings_provider.dart';
import 'package:trabcdefg/providers/theme_provider.dart';
import 'package:trabcdefg/providers/traccar_provider.dart';
import 'package:trabcdefg/screens/login_screen.dart';
import 'package:trabcdefg/screens/main_screen.dart';
import 'package:trabcdefg/screens/register_screen.dart';
import 'package:trabcdefg/screens/reports/chart_report_screen.dart';
import 'package:trabcdefg/screens/reports/combined_report_screen.dart';
import 'package:trabcdefg/screens/reports/events_report_screen.dart';
import 'package:trabcdefg/screens/reports/geofences_report_screen.dart';
import 'package:trabcdefg/screens/reports/logs_report_screen.dart';
import 'package:trabcdefg/screens/reports/positions_report_screen.dart';
import 'package:trabcdefg/screens/reports/route_report_screen.dart';
import 'package:trabcdefg/screens/reports/scheduled_reports_screen.dart';
import 'package:trabcdefg/screens/reports/stops_report_screen.dart';
import 'package:trabcdefg/screens/reports/summary_report_screen.dart';
import 'package:trabcdefg/screens/reports/trips_report_screen.dart';
import 'package:trabcdefg/screens/reset_password_screen.dart';
import 'package:trabcdefg/screens/splash_screen.dart';
import 'package:trabcdefg/services/api_client_factory.dart';
import 'package:trabcdefg/services/auth_service.dart';
import 'package:trabcdefg/services/auth_session_store.dart';
import 'package:trabcdefg/services/feedback.dart';
import 'package:trabcdefg/services/localization_service.dart';
import 'package:trabcdefg/services/map_navigation.dart';
import 'package:trabcdefg/services/websocket_service.dart';
import 'package:trabcdefg/src/generated_api/api.dart' as api;
import 'package:trabcdefg/src/utils/frame_stats.dart';
final Set<String> _registeredTimeagoLocales = <String>{};
bool _timeagoAllRegistered = false;

/// 按需註冊單一 TimeAgo 語系，避免冷啟動時一次實例化 38 個語系物件
void ensureTimeagoLocale(String? languageCode) {
  if (_timeagoAllRegistered || languageCode == null || languageCode.isEmpty) return;
  final normalized = languageCode.replaceAll('-', '_');
  if (_registeredTimeagoLocales.contains(normalized)) return;

  timeago.LookupMessages? messages;
  switch (normalized) {
    case 'ar':
      messages = timeago.ArMessages();
      break;
    case 'az':
      messages = timeago.AzMessages();
      break;
    case 'bn':
      messages = timeago.BnMessages();
      break;
    case 'ca':
      messages = timeago.CaMessages();
      break;
    case 'cs':
      messages = timeago.CsMessages();
      break;
    case 'da':
      messages = timeago.DaMessages();
      break;
    case 'de':
      messages = timeago.DeMessages();
      break;
    case 'en_short':
      messages = timeago.EnShortMessages();
      break;
    case 'et':
      messages = timeago.EtMessages();
      break;
    case 'fa':
      messages = timeago.FaMessages();
      break;
    case 'fi':
      messages = timeago.FiMessages();
      break;
    case 'fr':
      messages = timeago.FrMessages();
      break;
    case 'he':
      messages = timeago.HeMessages();
      break;
    case 'hi':
      messages = timeago.HiMessages();
      break;
    case 'hr':
      messages = timeago.HrMessages();
      break;
    case 'hu':
      messages = timeago.HuMessages();
      break;
    case 'id':
      messages = timeago.IdMessages();
      break;
    case 'it':
      messages = timeago.ItMessages();
      break;
    case 'ja':
      messages = timeago.JaMessages();
      break;
    case 'km':
      messages = timeago.KmMessages();
      break;
    case 'ko':
      messages = timeago.KoMessages();
      break;
    case 'lv':
      messages = timeago.LvMessages();
      break;
    case 'mn':
      messages = timeago.MnMessages();
      break;
    case 'nl':
      messages = timeago.NlMessages();
      break;
    case 'pl':
      messages = timeago.PlMessages();
      break;
    case 'pt_BR':
      messages = timeago.PtBrMessages();
      break;
    case 'ro':
      messages = timeago.RoMessages();
      break;
    case 'ru':
      messages = timeago.RuMessages();
      break;
    case 'sr':
      messages = timeago.SrMessages();
      break;
    case 'sv':
      messages = timeago.SvMessages();
      break;
    case 'ta':
      messages = timeago.TaMessages();
      break;
    case 'th':
      messages = timeago.ThMessages();
      break;
    case 'tk':
      messages = timeago.TkMessages();
      break;
    case 'tr':
      messages = timeago.TrMessages();
      break;
    case 'uk':
      messages = timeago.UkMessages();
      break;
    case 'vi':
      messages = timeago.ViMessages();
      break;
    case 'zh':
    case 'zh_TW':
    case 'zh_CN':
      messages = timeago.ZhMessages();
      break;
    case 'my':
      messages = MyMessages();
      break;
  }

  if (messages != null) {
    timeago.setLocaleMessages(normalized, messages);
    if (normalized.contains('_')) {
      timeago.setLocaleMessages(normalized.split('_').first, messages);
    }
    _registeredTimeagoLocales.add(normalized);
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  // Profile builds read a frame summary every 15 s from the console. Debug
  // builds only collect, so a normal debug run stays quiet.
  FrameStats.instance.install(reportInterval: kProfileMode ? const Duration(seconds: 15) : null);

  // 平行執行冷啟動首屏真正需要的最小初始化集合
  final results = await Future.wait([
    LiquidGlassWidgets.initialize(),
    SharedPreferences.getInstance(),
    AuthSessionStore.instance.load(),
    () async {
      await Hive.initFlutter();
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ReportSummaryHiveAdapter());
      if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(RoutePositionsHiveAdapter());
      await Hive.openBox('ui_settings');
    }(),
  ]);

  final prefs = results[1] as SharedPreferences;
  final savedUrl = prefs.getString('traccarServerUrl');
  final savedLanguageCode = prefs.getString('saved_language_code');
  final savedTabIndex = prefs.getInt('last_main_tab_index') ?? 0;
  final hasSession = (AuthSessionStore.instance.sessionId ?? '').isNotEmpty;

  // 僅初始化當前語系，其餘語系改為首幀後或切換語系時按需載入
  final effectiveLocale = savedLanguageCode != null ? LocalizationService.getLocaleFromLang(savedLanguageCode) : (Get.deviceLocale ?? LocalizationService.fallbackLocale);
  ensureTimeagoLocale(effectiveLocale.toString());

  runApp(
    LiquidGlassWidgets.wrap(
      child: TraccarApp(initialUrl: savedUrl, initialLanguageCode: savedLanguageCode, initialTabIndex: savedTabIndex, hasSession: hasSession),
      brightnessResolver: Theme.maybeBrightnessOf,
      // The glass package measures real raster timings and drops a quality
      // tier only when the device misses the frame budget. The app never asks
      // for premium surfaces, so standard is the ceiling; the adapter still
      // steps down to minimal on hardware that cannot hold 60/90/120 Hz.
      adaptiveQuality: true,
      adaptiveConfig: GlassAdaptiveScopeConfig(
        minQuality: GlassQuality.minimal,
        maxQuality: GlassQuality.standard,
        initialQuality: GlassQuality.standard,
        targetFrameMs: displayFrameBudgetMs(),
        onQualityChanged: kDebugMode || kProfileMode ? (from, to) => debugPrint('GlassQuality ${from.name} -> ${to.name}') : null,
        debugLogDiagnostics: kDebugMode,
      ),
    ),
  );

  // 首幀繪製後在背景補齊當前語系日期格式，不阻塞冷啟動時間
  WidgetsBinding.instance.addPostFrameCallback((_) {
    initializeDateFormatting(effectiveLocale.toString());
  });
}

class TraccarApp extends StatelessWidget {
  final String? initialUrl;
  final String? initialLanguageCode;
  final int initialTabIndex;
  final bool hasSession;

  const TraccarApp({super.key, this.initialUrl, this.initialLanguageCode, this.initialTabIndex = 0, this.hasSession = false});

  @override
  Widget build(BuildContext context) {
    // 已有 session 時直接進 /main，避免多經過一層 Splash 頁面轉場與網路阻塞
    final String initialRoute = hasSession ? '/main' : '/login';

    return MultiProvider(
      providers: [
        Provider<api.ApiClient>(create: (_) => ApiClientFactory.create(initialUrl != null ? '$initialUrl/api' : AppConstants.traccarApiUrl)),
        Provider<AuthService>(create: (context) => AuthService(apiClient: context.read<api.ApiClient>())),
        Provider<WebSocketService>(create: (_) => WebSocketService(), dispose: (_, service) => service.dispose()),
        ChangeNotifierProvider<TraccarProvider>(
          create: (context) {
            final provider = TraccarProvider(apiClient: context.read<api.ApiClient>(), webSocketService: context.read<WebSocketService>(), authService: context.read<AuthService>());
            final sessionId = AuthSessionStore.instance.sessionId;
            if (sessionId != null && sessionId.isNotEmpty && provider.sessionId != sessionId) {
              provider.setSessionId(sessionId);
            }
            return provider;
          },
        ),
        ChangeNotifierProvider<MapStyleProvider>(create: (_) => MapStyleProvider()),
        ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<SettingsProvider>(create: (_) => SettingsProvider()),
        ChangeNotifierProvider<MapNavigation>(create: (_) => MapNavigation()),
      ],
      child: Consumer2<ThemeProvider, SettingsProvider>(
        builder: (context, themeProvider, settingsProvider, child) {
          return GetMaterialApp(
            debugShowCheckedModeBanner: false,
            title: 'Trabcdefg',
            scaffoldMessengerKey: FeedbackService.messengerKey,
            theme: themeProvider.getTheme(Brightness.light),
            darkTheme: themeProvider.getTheme(Brightness.dark),
            themeMode: themeProvider.themeMode,
            builder: (context, child) {
              final data = MediaQuery.of(context);
              final double systemScale = data.textScaler.scale(1.0);
              final double combinedScale = (systemScale * settingsProvider.fontSizeScale).clamp(0.6, 3.0);
              final brightness = Theme.of(context).brightness;
              final Locale activeLocale = Get.locale ?? LocalizationService.fallbackLocale;
              final TextDirection textDirection = LocalizationService.isRtl(activeLocale) ? TextDirection.rtl : TextDirection.ltr;
              return MediaQuery(
                data: data.copyWith(textScaler: TextScaler.linear(combinedScale)),
                child: Directionality(
                  textDirection: textDirection,
                  child: CupertinoTheme(
                    data: CupertinoThemeData(brightness: brightness),
                    child: child!,
                  ),
                ),
              );
            },
            translations: LocalizationService(),
            locale: initialLanguageCode != null ? LocalizationService.getLocaleFromLang(initialLanguageCode!) : Get.deviceLocale ?? LocalizationService.fallbackLocale,
            fallbackLocale: LocalizationService.fallbackLocale,
            initialRoute: initialRoute,
            routes: {
              '/': (context) => const SplashScreen(),
              '/login': (context) => const LoginScreen(),
              '/main': (context) => MainScreen(initialTabIndex: initialTabIndex),
              '/register': (context) => const RegisterScreen(),
              '/reset-password': (context) => const ResetPasswordScreen(),
              '/reports/combined': (context) => const CombinedReportScreen(),
              '/reports/summary': (context) => const SummaryReportScreen(),
              '/reports/stops': (context) => const StopsReportScreen(),
              '/reports/route': (context) => const RouteReportScreen(),
              '/reports/trips': (context) => const TripsReportScreen(),
              '/reports/events': (context) => const EventsReportScreen(),
              '/reports/geofences': (context) => const GeofencesReportScreen(),
              '/reports/chart': (context) => const ChartReportScreen(),
              '/reports/positions': (context) => const PositionsReportScreen(),
              '/reports/logs': (context) => const LogsReportScreen(),
              '/reports/scheduled': (context) => const ScheduledReportsScreen(),
            },
          );
        },
      ),
    );
  }
}
