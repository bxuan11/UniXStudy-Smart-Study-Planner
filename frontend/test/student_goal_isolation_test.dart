import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/services/student_local_storage.dart';

/// Tests the real StudentLocalStorage implementation without a live server.
/// The secure-storage plugin is mocked to simulate a change of signed-in user.
/// No real access tokens, passwords or Supabase records are used.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  String? currentAccessToken;
  // UX_ACADEMIC_CLOUD_V1: mock transport, not a real RLS integration test.
  final cloud = <String, dynamic>{};

  String fakeJwtFor(String userId) {
    String part(Map<String, dynamic> claims) =>
        base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '');

    return '${part({'alg': 'none', 'typ': 'JWT'})}'
        '.${part({'sub': userId})}.test-signature';
  }

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          if (call.method == 'read') {
            final arguments = call.arguments;
            if (arguments is Map && arguments['key'] == 'access_token') {
              return currentAccessToken;
            }
            return null;
          }
          // No real secure storage writes are needed for these read-only login mocks.
          if (call.method == 'write' || call.method == 'delete') {
            return null;
          }
          throw PlatformException(
            code: 'unexpected_method',
            message: call.method,
          );
        });
  });

  setUp(() async {
    cloud.clear();
    StudentLocalStorage.testClient = MockClient((request) async {
      final token = request.headers['Authorization']!.substring(7);
      final claims =
          jsonDecode(
                utf8.decode(
                  base64Url.decode(base64Url.normalize(token.split('.')[1])),
                ),
              )
              as Map;
      final parts = request.url.pathSegments;
      final key = '${claims['sub']}:${parts[1]}';
      final body = jsonDecode(request.body) as Map;
      if (request.method == 'PUT' ||
          (!cloud.containsKey(key) && body['payload'] != null)) {
        cloud[key] = body['payload'];
      }
      return http.Response(jsonEncode({'payload': cloud[key]}), 200);
    });
    SharedPreferences.setMockInitialValues(<String, Object>{});
    currentAccessToken = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  });

  tearDownAll(() {
    StudentLocalStorage.testClient?.close();
    StudentLocalStorage.testClient = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  test('S01: Student B cannot read Student A CGPA goal', () async {
    currentAccessToken = fakeJwtFor('student-A-uuid');
    final aGoal = <String, dynamic>{
      'previous_cgpa': 3.00,
      'previous_credits': 60,
      'target_cgpa': 3.10,
      'predicted_grades': <String, double>{'101': 3.0},
    };

    expect(await StudentLocalStorage.saveGoal(aGoal), isTrue);
    expect((await StudentLocalStorage.readGoal())?['target_cgpa'], 3.10);

    // Simulate logging out A and logging in B on the same device.
    currentAccessToken = fakeJwtFor('student-B-uuid');
    expect(
      await StudentLocalStorage.readGoal(),
      isNull,
      reason: 'Student B must not inherit Student A\'s goal',
    );
  });

  test('S02: Student A goal survives B login and B goal save', () async {
    currentAccessToken = fakeJwtFor('student-A-uuid');
    await StudentLocalStorage.saveGoal(<String, dynamic>{'target_cgpa': 3.10});

    currentAccessToken = fakeJwtFor('student-B-uuid');
    await StudentLocalStorage.saveGoal(<String, dynamic>{'target_cgpa': 3.50});
    expect((await StudentLocalStorage.readGoal())?['target_cgpa'], 3.50);

    currentAccessToken = fakeJwtFor('student-A-uuid');
    expect((await StudentLocalStorage.readGoal())?['target_cgpa'], 3.10);
  });

  test('S03: clearing B goal does not delete A goal', () async {
    currentAccessToken = fakeJwtFor('student-A-uuid');
    await StudentLocalStorage.saveGoal(<String, dynamic>{'target_cgpa': 3.10});

    currentAccessToken = fakeJwtFor('student-B-uuid');
    await StudentLocalStorage.saveGoal(<String, dynamic>{'target_cgpa': 3.50});
    await StudentLocalStorage.clearGoal();
    expect(await StudentLocalStorage.readGoal(), isNull);

    currentAccessToken = fakeJwtFor('student-A-uuid');
    expect((await StudentLocalStorage.readGoal())?['target_cgpa'], 3.10);
  });

  test('S04: What-If simulation keys differ for A and B', () async {
    currentAccessToken = fakeJwtFor('student-A-uuid');
    final aKey = await StudentLocalStorage.scopedKey(
      'gpa_what_if_simulation_v1',
    );

    currentAccessToken = fakeJwtFor('student-B-uuid');
    final bKey = await StudentLocalStorage.scopedKey(
      'gpa_what_if_simulation_v1',
    );

    expect(aKey, isNot(bKey));
    expect(aKey, isNot('gpa_what_if_simulation_v1'));
    expect(bKey, isNot('gpa_what_if_simulation_v1'));
  });

  test('S06: saved goal survives local preferences clearing', () async {
    currentAccessToken = fakeJwtFor('student-A-uuid');
    await StudentLocalStorage.saveGoal({'target_cgpa': 3.5});
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    expect((await StudentLocalStorage.readGoal())?['target_cgpa'], 3.5);
  });
  test('S07: legacy goal migrates once; reset does not resurrect it', () async {
    currentAccessToken = fakeJwtFor('student-A-uuid');
    final key = await StudentLocalStorage.scopedKey(
      'unixstudy_applied_goal_v2',
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode({'target_cgpa': 3.4}));
    expect((await StudentLocalStorage.readGoal())?['target_cgpa'], 3.4);
    await StudentLocalStorage.clearGoal();
    await prefs.setString(key, jsonEncode({'target_cgpa': 3.4}));
    expect(await StudentLocalStorage.readGoal(), isNull);
  });
  test('S05: no active account cannot access student local goals', () async {
    currentAccessToken = null;
    await expectLater(StudentLocalStorage.readGoal(), throwsStateError);
  });
}
