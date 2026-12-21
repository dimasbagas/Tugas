import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mathlockv2/config/app_config.dart';
import 'package:mathlockv2/screens/math_lock_screen.dart';
import 'package:mathlockv2/services/app_lock_native_service.dart';
import 'package:mathlockv2/services/database_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('generateQuestion', () {
    test('Level 0 (SD) menghasilkan soal aritmatika valid', () {
      for (int i = 0; i < 50; i++) {
        final q = generateQuestion(0);
        expect(q['question'], isA<String>());
        expect((q['question'] as String).isNotEmpty, isTrue);
        expect(q['answer'], isA<int>());
        expect(q['answer'] as int, greaterThanOrEqualTo(0));
      }
    });

    test('Level 1 (SMP) menghasilkan soal perkalian + tambah/kurang valid', () {
      for (int i = 0; i < 50; i++) {
        final q = generateQuestion(1);
        final question = q['question'] as String;
        final answer = q['answer'] as int;
        expect(question.contains('×'), isTrue);

        final parts = question.split(' ');
        expect(parts.length, 5);
        final a = int.parse(parts[0]);
        final b = int.parse(parts[2]);
        final op = parts[3];
        final c = int.parse(parts[4]);
        final expected = op == '+' ? a * b + c : a * b - c;
        expect(answer, expected);
      }
    });

    test('Level 2 (SMA) menghasilkan soal pangkat, akar, atau campuran valid', () {
      for (int i = 0; i < 50; i++) {
        final q = generateQuestion(2);
        expect(q['question'], isA<String>());
        expect((q['question'] as String).isNotEmpty, isTrue);
        expect(q['answer'], isA<int>());
        expect(q['answer'] as int, greaterThan(0));
      }
    });

    test('Level 3 (PT/Pakar) menghasilkan persamaan aljabar non-trivial', () {
      for (int i = 0; i < 50; i++) {
        final q = generateQuestion(3);
        final question = q['question'] as String;
        final answer = q['answer'] as int;
        expect(question.startsWith('Cari x: '), isTrue);
        expect(question.contains('='), isTrue);
        expect(answer, inInclusiveRange(-12, 12));
        expect(answer, isNot(0));
        expect(answer, isNot(1));
        expect(answer, isNot(-1));
      }
    });
  });

  group('UnlockEvent serialization', () {
    test('toMap dan fromMap menjaga semua field termasuk relockIntervalMinutes', () {
      const event = UnlockEvent(
        id: 42,
        packageName: 'com.instagram.android',
        appName: 'Instagram',
        timestamp: 1700000000000,
        success: true,
        attempts: 2,
        durationMs: 4500,
        formula: '12 × 5 + 7',
        answer: 67,
        isSynced: true,
        sessionId: 'com.instagram.android-1700000000000',
        sessionStartMs: 1700000000000,
        sessionEndMs: 1700000900000,
        lockReason: 'relock',
        forcedExit: false,
        isRetry: true,
        relockIntervalMinutes: 30,
      );

      final map = event.toMap();
      expect(map['relockIntervalMinutes'], 30);
      expect(map['lockReason'], 'relock');
      expect(map['isRetry'], 1);
      expect(map['forcedExit'], 0);

      final restored = UnlockEvent.fromMap(map);
      expect(restored.id, 42);
      expect(restored.packageName, 'com.instagram.android');
      expect(restored.appName, 'Instagram');
      expect(restored.success, isTrue);
      expect(restored.attempts, 2);
      expect(restored.durationMs, 4500);
      expect(restored.formula, '12 × 5 + 7');
      expect(restored.answer, 67);
      expect(restored.isSynced, isTrue);
      expect(restored.sessionId, 'com.instagram.android-1700000000000');
      expect(restored.lockReason, 'relock');
      expect(restored.forcedExit, isFalse);
      expect(restored.isRetry, isTrue);
      expect(restored.relockIntervalMinutes, 30);
    });

    test('fromMap memberi nilai fallback aman untuk row database lama', () {
      final legacyRow = {
        'id': 1,
        'packageName': 'com.zhiliaoapp.musically',
        'appName': 'TikTok',
        'timestamp': 1690000000000,
        'success': 0,
        'attempts': 3,
        'durationMs': 9000,
        'formula': '5 + 5',
        'answer': 10,
      };

      final restored = UnlockEvent.fromMap(legacyRow);
      expect(restored.isSynced, isFalse);
      expect(restored.sessionId, '');
      expect(restored.sessionStartMs, 0);
      expect(restored.sessionEndMs, 0);
      expect(restored.lockReason, 'initial');
      expect(restored.forcedExit, isFalse);
      expect(restored.isRetry, isFalse);
      expect(restored.relockIntervalMinutes, 0);
    });
  });

  group('AppLockNativeService', () {
    const channel = MethodChannel('com.example.mathlockv2/applock');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final nativeService = AppLockNativeService();

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('mengembalikan fallback aman jika plugin native tidak tersedia', () async {
      expect(await nativeService.checkUsagePermission(), isFalse);
      expect(await nativeService.checkOverlayPermission(), isFalse);
      expect(await nativeService.checkBatteryOptimizationPermission(), isFalse);
      expect(await nativeService.getLockedApps(), isEmpty);
    });

    test('mengirim payload updateLockedApps dengan format yang benar', () async {
      MethodCall? captured;
      messenger.setMockMethodCallHandler(channel, (call) async {
        captured = call;
        return null;
      });

      await nativeService.updateLockedApps(
        [
          {'package': 'com.instagram.android', 'name': 'Instagram'},
        ],
        2,
        relockIntervalMinutes: 10,
      );

      expect(captured, isNotNull);
      expect(captured!.method, 'updateLockedApps');
      expect(captured!.arguments, {
        'apps': [
          {'package': 'com.instagram.android', 'name': 'Instagram'},
        ],
        'difficulty': 2,
        'relockIntervalMinutes': 10,
      });
    });
  });

  group('AppConfig', () {
    test('flag produksi terkonfigurasi dengan aman', () {
      expect(AppConfig.enableAppLock, isTrue);
      expect(AppConfig.enableAds, isFalse);
      expect(AppConfig.enablePremiumRestrictions, isFalse);
    });
  });
}

