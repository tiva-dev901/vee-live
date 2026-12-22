import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vee_live/open_beta/verification_notice.dart';
import 'package:vee_live/open_beta/google_entry_contract.dart';
import 'package:vee_live/open_beta/lobby.dart';

const syntheticUser = '58d66461-997d-41aa-81b6-2b36baedaf44';
const syntheticRoom = '52d9cdbe-7cf1-4b0a-ae23-0012445f0c1e';
const syntheticLease = '64ae6193-56ec-4e85-aaf9-9b096451fb93';
const syntheticAlias = '4a4c67a8-c804-407f-84ee-2c002a0735f2';
const localOnlySession = (
  accountId: syntheticUser,
  sessionToken: 'synthetic-session-do-not-send',
  expired: false,
);
const validAgeReply = (
  status: 200,
  data: {'accepted': true, 'notice': veeNoticeVersion},
);

void main() {
  test(
    'exact Google entry checks current approved 18+ before token exchange',
    () async {
      final calls = <String>[];
      final passed = await finishOpenBetaGoogle(
        googleIdToken: 'synthetic-id-token',
        googleBasicAccessToken: 'synthetic-basic-token',
        stillAllowed: () => true,
        preflight: (version, age, agreed, token) async {
          calls.add('preflight');
          expect(
            (version, age, agreed, token),
            (veeNoticeVersion, 18, true, 'synthetic-id-token'),
          );
          return validAgeReply;
        },
        exchange: (id, access) async {
          calls.add('exchange');
          expect((id, access), ('synthetic-id-token', 'synthetic-basic-token'));
          return localOnlySession;
        },
        currentUser: () async {
          calls.add('canonical');
          return (
            accountId: syntheticUser,
            confirmedEmail: true,
            provider: 'google',
          );
        },
        discardExact: (_) async => calls.add('unexpected signout'),
      );
      expect(passed, syntheticUser);
      expect(calls, ['preflight', 'exchange', 'canonical']);
    },
  );

  test(
    'wrong, unavailable, stale or revoked age receipt never exchanges',
    () async {
      for (final reply in <GoogleAgeReceipt>[
        (status: 403, data: validAgeReply.data),
        (status: 200, data: {'accepted': true, 'notice': 'stale'}),
        (status: 200, data: {'accepted': false, 'notice': veeNoticeVersion}),
        (status: 200, data: {...validAgeReply.data, 'extra': 1}),
        (status: 200, data: null),
        validAgeReply,
      ]) {
        var current = true;
        final out = await finishOpenBetaGoogle(
          googleIdToken: 'id-only',
          googleBasicAccessToken: 'basic-only',
          stillAllowed: () => current,
          preflight: (_, _, _, _) async {
            if (identical(reply, validAgeReply)) current = false;
            return reply;
          },
          exchange: (_, _) async =>
              throw StateError('exchange must stay closed'),
          currentUser: () async => throw StateError('no canonical session yet'),
          discardExact: (_) async => throw StateError('nothing to discard'),
        );
        expect(out, isNull);
      }
    },
  );

  test('a superseded or noncanonical exchange discards only the created local session', () async {
    for (final invalid in <CanonicalBetaGoogleAccount?>[
      null,
      (
        accountId: 'another synthetic identity',
        confirmedEmail: true,
        provider: 'google',
      ),
      (accountId: syntheticUser, confirmedEmail: false, provider: 'google'),
      (accountId: syntheticUser, confirmedEmail: true, provider: 'email'),
      (accountId: syntheticUser, confirmedEmail: true, provider: 'google'),
    ]) {
      final discarded = <PendingBetaGoogleSession>[];
      var current = true;
      final out = await finishOpenBetaGoogle(
        googleIdToken: 'id-only',
        googleBasicAccessToken: 'basic-only',
        stillAllowed: () => current,
        preflight: (_, _, _, _) async => validAgeReply,
        exchange: (_, _) async => localOnlySession,
        currentUser: () async {
          if (invalid?.accountId == syntheticUser &&
              invalid?.confirmedEmail == true &&
              invalid?.provider == 'google') {
            current = false;
          }
          return invalid;
        },
        discardExact: (p) async => discarded.add(p),
      );
      expect(out, isNull);
      expect(discarded, [localOnlySession]);
    }
  });

  testWidgets(
    'exact open-beta room notice rejects one changed letter before room RPCs',
    (t) async {
      final incoming = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: OpenBetaLobby(
            actor: syntheticUser,
            requireApprovedNotice: true,
            onSignOut: () async {},
            rpc: (n, _) async {
              incoming.add(n);
              expect(n, 'fixture_my_notice');
              return {
                'version': veeNoticeVersion,
                'body_ar': '$veeBeforeRoomsNotice.',
                'minimum_age': 18,
                'generation': 4,
                'accepted': true,
              };
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(incoming, ['fixture_my_notice']);
      expect(find.text('الدخول مش متاح للحساب ده دلوقتي.'), findsOneWidget);
      expect(find.byKey(const ValueKey('beta-consent-accept')), findsNothing);
    },
  );

  testWidgets(
    'the actual beta lobby rechecks notice and enters only on a separate tap',
    (t) async {
      await t.binding.setSurfaceSize(const Size(420, 1100));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final calls = <String>[];
      var agreed = false;
      var generation = 4;
      await t.pumpWidget(
        MaterialApp(
          home: OpenBetaLobby(
            actor: syntheticUser,
            requireApprovedNotice: true,
            onSignOut: () async {},
            rpc: (n, p) async {
              calls.add(n);
              switch (n) {
                case 'fixture_my_notice':
                  return {
                    'version': veeNoticeVersion,
                    'body_ar': veeBeforeRoomsNotice,
                    'minimum_age': 18,
                    'generation': generation,
                    'accepted': agreed,
                  };
                case 'fixture_accept_notice':
                  expect(p, {
                    'observed_version': veeNoticeVersion,
                    'observed_generation': generation,
                    'minimum_age_asserted': 18,
                    'agreed': true,
                  });
                  if (generation++ == 4) return false;
                  return agreed = true;
                case 'fixture_my_profile':
                  expect(agreed, true);
                  return {'nickname': 'Synthetic tester'};
                case 'fixture_list_rooms':
                  expect(agreed, true);
                  return [
                    {'id': syntheticRoom, 'title': 'Synthetic room'},
                  ];
                case 'fixture_enter':
                  expect(p, {'room_key': syntheticRoom});
                  return syntheticLease;
                case 'fixture_voice_roster':
                  expect(p, {
                    'room_key': syntheticRoom,
                    'session_key': syntheticLease,
                  });
                  return {
                    'seat_count': 9,
                    'members': [
                      {
                        'alias': syntheticAlias,
                        'display_name': 'Synthetic tester',
                        'seat': null,
                        'requested_mic': false,
                        'is_self': true,
                      },
                    ],
                  };
                case 'fixture_leave':
                  return true;
                default:
                  throw StateError('unexpected local action');
              }
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(veeBeforeRoomsNotice), findsOneWidget);
      final box = find.byKey(const ValueKey('beta-consent-check'));
      final button = find.byKey(const ValueKey('beta-consent-accept'));
      expect(t.widget<TextButton>(button).onPressed, isNull);
      await t.ensureVisible(box);
      await t.tap(box);
      await t.pump();
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(t.widget<TextButton>(button).onPressed, isNull);
      expect(calls.where((s) => s == 'fixture_enter'), isEmpty);
      await t.ensureVisible(box);
      await t.tap(box);
      await t.pump();
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(calls.where((s) => s == 'fixture_enter'), isEmpty);
      await t.tap(find.text('Synthetic room'));
      await t.pumpAndSettle();
      expect(calls.where((s) => s == 'fixture_enter'), hasLength(1));
      expect(calls.where((s) => s == 'fixture_voice_roster'), hasLength(1));
      expect(
        calls.where(
          (s) => s == 'fixture_set_mic' || s == 'fixture_claim_seat',
        ),
        isEmpty,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
