import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledgerfly/api/api_client.dart';
import 'package:ledgerfly/api/models.dart';
import 'package:ledgerfly/app/router.dart';
import 'package:ledgerfly/app/theme.dart';
import 'package:ledgerfly/features/auth/session.dart';
import 'package:ledgerfly/features/messages/message_settings.dart';
import 'package:ledgerfly/features/messages/review_queue.dart';
import 'package:ledgerfly/features/transactions/outbox.dart';
import 'package:sms_inbox/sms_inbox.dart';

const currency = {'id': '1', 'code': 'BDT', 'name': 'Taka', 'decimal_places': 2};
const card = {'id': 'card', 'name': 'City Card', 'type': 'asset', 'currency': currency, 'account_number': '1234 5678 4567'};
const wallet = {'id': 'wallet', 'name': 'Wallet', 'type': 'asset', 'currency': currency};

const purchase = 'BDT 3,450.00 has been debited from your A/C 123***4567 at AGORA GULSHAN. Avl Bal: BDT 20,000.00';
final receivedAt = DateTime(2027, 1, 2, 12, 30);

class FakeSession extends SessionNotifier {
  @override
  Future<Session?> build() async => const Session(serverUrl: 'http://server', token: 'token');
}

class FakeApi extends ApiClient {
  FakeApi() : super(baseUrl: 'http://server');

  final posts = <(String, Json)>[];
  final uploads = <Map<String, Object>>[];
  ApiException? failure;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => switch (path) {
    'ledgers' => {
      'data': [
        {
          'id': 'home',
          'name': 'Home',
          'role': 'owner',
          'primary_currency': currency,
          'default_account_id': 'wallet',
          'fiscal_year_start': '01-01',
        },
      ],
    },
    'ledgers/home/accounts' => {
      'data': [wallet, card],
    },
    'ledgers/home/autocomplete/frequent' => {'data': <String, dynamic>{}},
    _ => {
      'data': <dynamic>[],
      'meta': {'last_page': 1},
    },
  };

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    if (failure != null) throw failure!;
    posts.add((path, body! as Json));
    return {
      'data': {'id': '01jgroup'},
    };
  }

  @override
  Future<dynamic> upload(String path, {required String filePath, required Map<String, Object> fields}) async => uploads.add(fields);
}

class FakeInbox extends SmsInbox {
  FakeInbox(this.all);

  final List<Sms> all;
  bool allowed = true;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> hasPermission() async => allowed;

  @override
  Future<List<Sms>> messages({required DateTime since, List<String>? senders}) async =>
      all.where((sms) => sms.receivedAt.isAfter(since) && (senders?.contains(sms.sender) ?? true)).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late FakeApi api;
  late FakeInbox inbox;

  ProviderContainer start() {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sessionProvider.overrideWith(FakeSession.new),
        apiProvider.overrideWithValue(api),
        smsInboxProvider.overrideWithValue(inbox),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ledgerfly');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    FlutterSecureStorage.setMockInitialValues({
      'sms_senders': '["CITYBANK"]',
      'sms_since': '${receivedAt.subtract(const Duration(hours: 1)).millisecondsSinceEpoch}',
    });
    api = FakeApi();
    inbox = FakeInbox([
      Sms(sender: 'CITYBANK', text: purchase, receivedAt: receivedAt),
      Sms(sender: 'CITYBANK', text: '123456 is your OTP for BDT 90.00 at DARAZ', receivedAt: receivedAt.add(const Duration(minutes: 1))),
      Sms(sender: 'Friend', text: 'I paid Tk 500 to the driver', receivedAt: receivedAt),
    ]);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  DetectedMessage message(String text) => DetectedMessage.from(text: text, sender: 'CITYBANK', receivedAt: receivedAt)!;

  test('collects transactions from chosen senders once and keeps them after a restart', () async {
    final container = start();
    await container.read(reviewProvider.notifier).collect();
    await container.read(reviewProvider.notifier).collect();
    expect([for (final item in await container.read(reviewProvider.future)) item.text], [purchase]);

    final restarted = await start().read(reviewProvider.future);
    expect(restarted.single.sameAs(message(purchase)), isTrue);
  });

  test('a dismissed message does not come back', () async {
    final container = start();
    final notifier = container.read(reviewProvider.notifier);
    await notifier.collect();
    await notifier.remove((await container.read(reviewProvider.future)).single);
    await notifier.collect();
    expect(await container.read(reviewProvider.future), isEmpty);
  });

  test('reads nothing without permission', () async {
    inbox.allowed = false;
    final container = start();
    await container.read(reviewProvider.notifier).collect();
    expect(await container.read(reviewProvider.future), isEmpty);
  });

  test('saving sends the transaction without the message text', () async {
    final container = start();
    final notifier = container.read(reviewProvider.notifier);
    await notifier.collect();
    final online = await notifier.save((await container.read(reviewProvider.future)).single, ledgerId: 'home', accountId: 'card');

    expect(online, isTrue);
    expect(api.posts.single.$1, 'ledgers/home/transactions');
    expect(api.posts.single.$2, {
      'transactions': [
        {
          'type': 'withdrawal',
          'date': '2027-01-02',
          'description': 'AGORA GULSHAN',
          'amount': '3450',
          'source_id': 'card',
          'destination_name': 'AGORA GULSHAN',
        },
      ],
    });
    expect(await container.read(reviewProvider.future), isEmpty);
  });

  test('saving offline queues it, and a rejected one stays for correction', () async {
    final container = start();
    final notifier = container.read(reviewProvider.notifier);
    await notifier.collect();
    final item = (await container.read(reviewProvider.future)).single;

    api.failure = ApiException('The account is closed.', status: 422);
    await expectLater(notifier.save(item, ledgerId: 'home', accountId: 'card'), throwsA(isA<ApiException>()));
    expect(await container.read(reviewProvider.future), hasLength(1));

    api.failure = ApiException('Could not reach the server.');
    expect(await notifier.save(item, ledgerId: 'home', accountId: 'card'), isFalse);
    expect(await container.read(reviewProvider.future), isEmpty);
    expect((await container.read(outboxProvider.future)).pending, hasLength(1));
  });

  test('finds the account by its number, then by the last choice', () {
    final accounts = [Account.fromJson(wallet), Account.fromJson(card)];
    expect(message(purchase).accountIn(accounts, 'home', const {})?.id, 'card');
    expect(message(purchase).accountIn(accounts, 'home', const {'home|4567': 'wallet'})?.id, 'wallet');
    expect(message('Paid Tk 60 to Rickshaw').accountIn(accounts, 'home', const {}), isNull);
    expect(message('Paid Tk 60 to Rickshaw').accountIn(accounts, 'home', const {'home|CITYBANK': 'card'})?.id, 'card');
  });

  test('points out a transaction that is already saved', () {
    Transaction saved(String amount, String date) => Transaction.fromJson({
      'id': '1',
      'group_id': '1',
      'type': 'withdrawal',
      'date': date,
      'description': 'Groceries',
      'source': {'id': 'card', 'name': 'City Card', 'type': 'asset'},
      'destination': {'id': '9', 'name': 'Agora', 'type': 'expense'},
      'currency': currency,
      'amount': amount,
    });
    expect(message(purchase).matchIn([saved('3450.00', '2027-01-01')]), isNotNull);
    expect(message(purchase).matchIn([saved('3450.00', '2026-12-30'), saved('3451.00', '2027-01-02')]), isNull);
  });

  test('an offline entry with a receipt is sent once', () async {
    final container = start();
    await container.read(sessionProvider.future);
    final photo = File('${dir.path}/photo.jpg')..writeAsStringSync('photo');
    final outbox = container.read(outboxProvider.notifier);
    await outbox.add('home', {'transactions': <Json>[]}, receiptPath: photo.path);
    await outbox.flush();
    await outbox.flush();

    expect(api.posts, hasLength(1));
    expect(api.uploads.single['attachable_id'], '01jgroup');
    expect((await container.read(outboxProvider.future)).pending, isEmpty);
  });

  /// The review list is kept in a real file, which fake test time does not wait for.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String link) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.defaultRouteNameTestValue = link;
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final container = start();
    await container.read(sessionProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: buildTheme(Brightness.light), routerConfig: container.read(routerProvider)),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle(tester);
  }

  testWidgets('a link that starts the app opens the add screen filled in', (tester) async {
    await open(tester, '/new?type=withdrawal&amount=60&title=Rickshaw');
    expect(tester.takeException(), isNull);
    expect(find.text('Rickshaw'), findsOneWidget);
    expect(find.text('Wallet'), findsOneWidget);
  });

  testWidgets('a shared message opens the add screen filled in with the right account', (tester) async {
    await open(tester, '/capture?text=${Uri.encodeQueryComponent(purchase)}');
    expect(find.text('New transaction'), findsOneWidget);
    expect(find.text('AGORA GULSHAN'), findsWidgets);
    expect(find.text('City Card'), findsOneWidget);
  });

  testWidgets('a shared message that is not a payment says so', (tester) async {
    await open(tester, '/capture?text=Hello');
    expect(find.text('No completed payment found in this text.'), findsOneWidget);
  });

  testWidgets('one tap saves when the account is known, and cash movements need a check', (tester) async {
    const cashOut = 'Cash Out Tk 2,000.00 to 01700000000 successful. Fee Tk 37.00. Balance Tk 10.00. TrxID ABC';
    File('${dir.path}/review.json').writeAsStringSync(jsonEncode([message(purchase).toJson(), message(cashOut).toJson()]));
    await open(tester, '/review');

    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Check and save'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(api.posts, hasLength(1));
    expect(find.text('AGORA GULSHAN'), findsNothing);
    expect(find.text('Cash withdrawn'), findsOneWidget);
  });
}
