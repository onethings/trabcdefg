import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/models/kartaview_photo.dart';
import 'package:trabcdefg/screens/street_view_screen.dart';
import 'package:trabcdefg/services/kartaview_service.dart';

class _EmptyCoverageService extends KartaViewService {
  @override
  Future<List<KartaViewPhoto>> nearbyPhotos(double latitude, double longitude, {int limit = 12, String? projection}) async => const [];
}

class _DownService extends KartaViewService {
  @override
  Future<List<KartaViewPhoto>> nearbyPhotos(double latitude, double longitude, {int limit = 12, String? projection}) async {
    throw const KartaViewException('down');
  }
}

void main() {
  Future<void> pumpScreen(WidgetTester tester, KartaViewService service) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StreetViewScreen(latitude: 37.7749, longitude: -122.4194, deviceName: 'Car', service: service),
      ),
    );
    // Settle the injected lookup without pumping a spinner forever.
    for (int i = 0; i < 6; i++) {
      await tester.pump();
    }
  }

  testWidgets('a street without KartaView coverage says so and offers a way out', (tester) async {
    await pumpScreen(tester, _EmptyCoverageService());

    expect(find.text('streetViewNoCoverage'), findsOneWidget);
    expect(find.text('streetViewNoCoverageHint'), findsOneWidget);
    expect(find.text('streetViewOpenInBrowser'), findsOneWidget);
    expect(find.text('sharedRetry'), findsOneWidget);
  });

  testWidgets('a failing lookup offers a retry instead of a blank page', (tester) async {
    await pumpScreen(tester, _DownService());

    expect(find.text('streetViewLoadFailed'), findsOneWidget);
    expect(find.text('sharedRetry'), findsOneWidget);
    expect(find.text('streetViewNoCoverage'), findsNothing);
  });
}
