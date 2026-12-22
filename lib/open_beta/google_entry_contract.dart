import 'verification_notice.dart';

typedef GoogleAgeReceipt = ({int status, Object? data});
typedef PendingBetaGoogleSession = ({
  String accountId,
  String sessionToken,
  bool expired,
});
typedef CanonicalBetaGoogleAccount = ({
  String accountId,
  bool confirmedEmail,
  String? provider,
});

// Offline tests inject fixture callbacks. There is no real identity adapter.
Future<String?> finishOpenBetaGoogle({
  required String googleIdToken,
  required String googleBasicAccessToken,
  required bool Function() stillAllowed,
  required Future<GoogleAgeReceipt> Function(
    String noticeVersion,
    int minimumAge,
    bool agreed,
    String idToken,
  )
  preflight,
  required Future<PendingBetaGoogleSession?> Function(String, String) exchange,
  required Future<CanonicalBetaGoogleAccount?> Function() currentUser,
  required Future<void> Function(PendingBetaGoogleSession) discardExact,
}) async {
  if (googleIdToken.isEmpty ||
      googleBasicAccessToken.isEmpty ||
      !stillAllowed()) {
    return null;
  }
  final response = await preflight(veeNoticeVersion, 18, true, googleIdToken);
  final receipt = response.data;
  if (response.status != 200 ||
      receipt is! Map ||
      receipt.length != 2 ||
      receipt['accepted'] != true ||
      receipt['notice'] != veeNoticeVersion ||
      !stillAllowed()) {
    return null;
  }
  PendingBetaGoogleSession? pending;
  var passed = false;
  try {
    pending = await exchange(googleIdToken, googleBasicAccessToken);
    if (pending == null ||
        pending.expired ||
        pending.sessionToken.isEmpty ||
        !stillAllowed()) {
      return null;
    }
    final confirmed = await currentUser();
    if (confirmed == null ||
        confirmed.accountId != pending.accountId ||
        !confirmed.confirmedEmail ||
        confirmed.provider != 'google' ||
        !stillAllowed()) {
      return null;
    }
    passed = true;
    return confirmed.accountId;
  } finally {
    if (!passed && pending != null && pending.sessionToken.isNotEmpty) {
      await discardExact(pending);
    }
  }
}
