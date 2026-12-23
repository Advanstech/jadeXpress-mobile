import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'api_cache.dart';
import 'api_client.dart';
import 'draft_queue.dart';

/// Clears the management ladder exactly like the API's `RolesGuard` does, so
/// the roster picker and a signed-in [StaffMember] agree on every role.
int roleLevelFor(String role) => switch (role.toLowerCase()) {
  'root' => 10,
  'super_admin' => 9,
  'owner' => 5,
  'manager' => 4,
  'head_pharmacist' => 4,
  'supervisor' => 3,
  'pharmacist' => 3,
  'stock_officer' => 2,
  'chemical' => 1,
  'cashier' => 1,
  _ => 0,
};

/// What came back from `POST /auth/refresh`.
///
/// The difference matters on a shop floor: a rejected token must end the
/// session, while an unreachable/rate-limited server must not — signing the
/// manager out because the Wi-Fi hiccuped is how everyone ends up queuing at
/// the login screen.
enum RefreshOutcome {
  /// A new access token is stored; retry the request now.
  refreshed,

  /// The API says the refresh token is invalid — the session is over.
  rejected,

  /// Network, timeout, 429 or a server fault. Keep the session, try again.
  unavailable,

  /// The user signed out (or someone else signed in) while this rotation was
  /// on the wire. Its tokens were discarded; the current session — if any —
  /// is not touched.
  superseded,
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.role,
    required this.storeId,
    this.avatarUrl,
    this.isActive = true,
  });

  final String id;
  final String firstName;
  final String lastName;
  final String role;
  final String storeId;
  final String? avatarUrl;

  /// False when an administrator has deactivated the account.
  final bool isActive;

  StaffMember copyWith({bool? isActive}) => StaffMember(
    id: id,
    firstName: firstName,
    lastName: lastName,
    role: role,
    storeId: storeId,
    avatarUrl: avatarUrl,
    isActive: isActive ?? this.isActive,
  );

  String get fullName => '$firstName $lastName'.trim();
  String get roleLabel => role.replaceAll('_', ' ');

  /// Mirrors `ROLE_HIERARCHY` in the API's `RolesGuard`.
  int get roleLevel => roleLevelFor(role);

  /// Roles allowed to sign off on managerial work — mirrors the API guards.
  /// Supervisor level clears end of day, refunds, purchase orders, payment
  /// requests and transfers; expenses need manager level.
  bool get canApprove => roleLevel >= 3;

  bool get canApproveExpenses => roleLevel >= 4;

  /// Roles that may read every staff member's work — sales, refunds, shifts
  /// and expenses. Mirrors `ALL_STAFF_VIEW_ROLES` in the API's branch-scope
  /// helper: the server enforces this, so the phone must not offer "Everyone"
  /// to anyone the API will pin to their own rows.
  bool get canViewAllStaffWork => const {
    'supervisor',
    'manager',
    'head_pharmacist',
    'owner',
    'root',
    'super_admin',
  }.contains(role.toLowerCase());

  bool get canSwitchBranches =>
      const {'owner', 'root', 'super_admin'}.contains(role.toLowerCase());

  // ── Purchasing ─────────────────────────────────────────────────────────────
  // Exact mirrors of the `@Roles(...)` lists on `SuppliersController`. Role
  // levels cannot express these: a stock officer (level 2) may raise and
  // receive a purchase order but may not pay for it, while a supervisor
  // (level 3) may approve one but may not raise it.

  /// `POST /suppliers/purchase-orders` and `/receive`.
  bool get canRaisePurchaseOrders => const {
    'manager',
    'owner',
    'stock_officer',
    'root',
    'super_admin',
  }.contains(role.toLowerCase());

  /// `PUT /purchase-orders/:id/approve|reject` and `DELETE /invoices/:id`.
  bool get canApprovePurchaseOrders => const {
    'manager',
    'owner',
    'supervisor',
    'root',
    'super_admin',
  }.contains(role.toLowerCase());

  /// `POST /purchase-orders/:id/pay` — manager and owner only.
  bool get canPayPurchaseOrders => const {
    'manager',
    'owner',
    'root',
    'super_admin',
  }.contains(role.toLowerCase());

  /// `POST/PUT/DELETE /suppliers` — manager and owner only.
  bool get canManageSuppliers => const {
    'manager',
    'owner',
    'root',
    'super_admin',
  }.contains(role.toLowerCase());

  /// `POST/PUT/DELETE /inventory/products`, `/inventory/adjustments` and
  /// `POST /uploads/product-photo`. The API's `@Roles('manager', 'owner',
  /// 'stock_officer')` resolves through its role hierarchy to stock-officer
  /// level and above, so a cashier opens the catalogue read-only.
  bool get canManageInventory => roleLevel >= 2;

  factory StaffMember.fromJson(Map<String, dynamic> json) => StaffMember(
    id: '${json['id']}',
    firstName: '${json['firstName'] ?? ''}',
    lastName: '${json['lastName'] ?? ''}',
    role: '${json['role'] ?? 'staff'}',
    storeId: '${json['storeId'] ?? ''}',
    avatarUrl: json['avatarUrl'] as String?,
    isActive: json['isActive'] != false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'firstName': firstName,
    'lastName': lastName,
    'role': role,
    'storeId': storeId,
    'avatarUrl': avatarUrl,
    'isActive': isActive,
  };
}

class Branch {
  const Branch({
    required this.id,
    required this.code,
    required this.name,
    this.city,
    this.status,
  });

  final String id;
  final String code;
  final String name;
  final String? city;
  final String? status;

  factory Branch.fromJson(Map<String, dynamic> json) => Branch(
    id: '${json['id']}',
    code: '${json['code'] ?? ''}',
    name: '${json['name'] ?? 'Branch'}',
    city: json['city'] as String?,
    status: json['status'] as String?,
  );
}

/// One signed-in device as listed by `GET /auth/sessions`.
class DeviceSession {
  const DeviceSession({
    required this.id,
    required this.device,
    required this.signedInAt,
    required this.lastUsedAt,
    required this.current,
    this.ip,
    this.userAgent,
    this.expiresAt,
  });

  final String id;
  final String device;
  final DateTime? signedInAt;
  final DateTime? lastUsedAt;
  final bool current;
  final String? ip;
  final String? userAgent;
  final DateTime? expiresAt;

  factory DeviceSession.fromJson(Map<String, dynamic> json) => DeviceSession(
    id: '${json['id']}',
    device: '${json['device'] ?? 'Device'}',
    signedInAt: DateTime.tryParse('${json['signedInAt'] ?? ''}'),
    lastUsedAt: DateTime.tryParse('${json['lastUsedAt'] ?? ''}'),
    current: json['current'] == true,
    ip: json['ip'] as String?,
    userAgent: json['userAgent'] as String?,
    expiresAt: DateTime.tryParse('${json['expiresAt'] ?? ''}'),
  );
}

/// Holds the signed-in staff member, tokens and the active branch.
///
/// The active store id is what the API scopes every query to, so it is stored
/// next to the tokens and restored on launch — exactly like
/// `jx_active_store_id` in the web clients.
class SessionController extends ChangeNotifier with WidgetsBindingObserver {
  SessionController({FlutterSecureStorage? storage, this.httpClient})
    : _storage = storage ?? const FlutterSecureStorage() {
    // A phone that sat in a pocket all morning comes back with an expired
    // access token. Renew it on resume so the first screen after unlocking is
    // instant instead of a 401 and a retry.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && isSignedIn) {
      unawaited(ensureFreshToken());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  static const _kAccess = 'jx_access_token';
  static const _kRefresh = 'jx_refresh_token';
  static const _kStaff = 'jx_staff';
  static const _kStore = 'jx_active_store_id';
  static const _kThemeMode = 'jx_theme_mode';

  final FlutterSecureStorage _storage;

  /// Test seam: widget tests inject a `MockClient`; production leaves it null
  /// and the client builds its own transport.
  final http.Client? httpClient;

  /// One encrypted read cache shared by the client and the tests. It stores
  /// the last confirmed GET payload per branch-and-staff key so the shell can
  /// keep rendering dashboards while the connection is down.
  late final ApiCache apiCache = ApiCache(SecureKeyValueStore(_storage));

  /// Offline draft queue — write operations that failed with a network error
  /// and were saved for the manager to review and replay when back online.
  late final DraftQueue drafts = DraftQueue(SecureKeyValueStore(_storage));

  late final ApiClient api = ApiClient(
    this,
    httpClient: httpClient,
    cache: apiCache,
    drafts: drafts,
  );

  /// Rotation uses the same transport as every other call, so tests can drive
  /// it with a `MockClient` — previously this was a top-level `http.post`,
  /// which made the one request that decides the session untestable.
  late final http.Client _transport = httpClient ?? http.Client();

  String? _accessToken;
  String? _refreshToken;
  StaffMember? _staff;
  String? _activeStoreId;
  String? _activeStoreName;
  List<Branch> _branches = const [];
  bool _ready = false;
  ThemeMode _themeMode = ThemeMode.system;

  /// One refresh at a time. The dashboard opens six requests in parallel; when
  /// the access token has expired they all get 401 in the same frame. Rotating
  /// once and handing every caller the same result is the difference between
  /// one new token and five reuse-detections against the same old one — which
  /// the API (correctly) treats as theft and answers by killing every session.
  Future<RefreshOutcome>? _refreshInFlight;

  /// When the current access token expires, read straight out of its `exp`
  /// claim. Knowing this lets the app refresh *before* a request fails instead
  /// of paying a round trip, a 401 and a retry on every screen after 15 minutes.
  DateTime? _accessExpiresAt;

  /// Session family of the current tokens (`sid` claim) — identifies this
  /// device in the sessions list.
  String? _sessionId;

  /// Proactive refreshes back off when the API is unreachable or throttled, so
  /// a shop on a dead Wi-Fi does not hammer the login bucket in a loop.
  DateTime? _refreshBlockedUntil;
  int _refreshBackoffSeconds = 2;

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  StaffMember? get staff => _staff;
  String? get activeStoreId => _activeStoreId;
  String? get activeStoreName => _activeStoreName;
  List<Branch> get branches => _branches;
  bool get isReady => _ready;
  bool get isSignedIn => _accessToken != null && _staff != null;
  String? get sessionId => _sessionId;
  DateTime? get accessExpiresAt => _accessExpiresAt;
  ThemeMode get themeMode => _themeMode;

  /// Restore the last session on launch. Tokens are validated lazily by the
  /// first API call, which transparently refreshes or signs out.
  Future<void> bootstrap() async {
    try {
      _accessToken = await _storage.read(key: _kAccess);
      _refreshToken = await _storage.read(key: _kRefresh);
      final rawStaff = await _storage.read(key: _kStaff);
      if (rawStaff != null) {
        _staff = StaffMember.fromJson(
          jsonDecode(rawStaff) as Map<String, dynamic>,
        );
      }
      _readClaims(_accessToken);
      _activeStoreId = await _storage.read(key: _kStore) ?? _staff?.storeId;
      _activeStoreName = _branchNameFor(_activeStoreId);
      final themeMode = await _storage.read(key: _kThemeMode);
      _themeMode = switch (themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      // Populate the draft-count notifier so the badge is correct at launch.
      unawaited(api.refreshDraftCount());
    } catch (_) {
      // A corrupt keystore entry must not brick the app — start signed out.
      _accessToken = null;
      _refreshToken = null;
      _staff = null;
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  /// Password sign-in. When a staff member was picked from the roster the
  /// `staffId` identifies them — same as the web POS — so no email is typed,
  /// stored, or exposed at all. The email path only remains for edge cases.
  Future<void> login({
    required String password,
    String? staffId,
    String? email,
  }) async {
    final body = <String, dynamic>{'password': password};
    if (staffId != null) {
      body['staffId'] = staffId;
    } else {
      body['email'] = email!.trim().toLowerCase();
    }
    final data =
        await api.post('auth/login', body: body) as Map<String, dynamic>;

    _accessToken = data['accessToken'] as String?;
    _refreshToken = data['refreshToken'] as String?;
    _staff = StaffMember.fromJson(data['staff'] as Map<String, dynamic>);
    _activeStoreId = _staff!.storeId;
    _activeStoreName = _branchNameFor(_activeStoreId);
    _readClaims(_accessToken);
    _clearBackoff();

    await _persist();
    notifyListeners();
    // Non-blocking: the shell can render before the branch list arrives.
    unawaited(loadBranches());
  }

  /// PIN sign-in — the fast path shared with the POS tills. The API accepts
  /// `staffId + storeId` (picker) or `email`; the mobile picker always has both.
  Future<void> pinLogin({
    required String staffId,
    required String storeId,
    required String pin,
  }) async {
    final data = await api.post(
      'auth/pin-login',
      body: {'staffId': staffId, 'storeId': storeId, 'pin': pin},
    ) as Map<String, dynamic>;

    _accessToken = data['accessToken'] as String?;
    _refreshToken = data['refreshToken'] as String?;
    _staff = StaffMember.fromJson(data['staff'] as Map<String, dynamic>);
    _activeStoreId = _staff!.storeId;
    _activeStoreName = _branchNameFor(_activeStoreId);
    _readClaims(_accessToken);
    _clearBackoff();

    await _persist();
    notifyListeners();
    unawaited(loadBranches());
  }

  Future<void> loadBranches() async {
    try {
      final raw = await api.get('branches');
      final rows = raw is List ? raw : const [];
      _branches = rows
          .whereType<Map>()
          .map((r) => Branch.fromJson(Map<String, dynamic>.from(r)))
          .toList();
      _activeStoreName = _branchNameFor(_activeStoreId);
      notifyListeners();
    } catch (_) {
      // Owners keep the branch they were on; the list is cosmetic.
    }
  }

  /// Returns the outcome of a rotation, sharing one in-flight request between
  /// every caller (see [_refreshInFlight]).
  Future<RefreshOutcome> refreshTokens() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    // Store the future before returning it, so a caller that arrives one
    // microtask later joins this rotation instead of starting a second one.
    final attempt = _refreshOnce().whenComplete(() => _refreshInFlight = null);
    _refreshInFlight = attempt;
    return attempt;
  }

  Future<RefreshOutcome> _refreshOnce() async {
    final token = _refreshToken;
    if (token == null) return RefreshOutcome.rejected;
    try {
      final res = await _transport
          .post(
            Uri.parse('${ApiClient.baseUrl}/auth/refresh'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'refreshToken': token}),
          )
          .timeout(const Duration(seconds: 20));
      // Only an explicit rejection ends the session. A 429 (rate limit) or a
      // 5xx says nothing about the token's validity.
      if (res.statusCode == 401 || res.statusCode == 403) {
        return RefreshOutcome.rejected;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return RefreshOutcome.unavailable;
      }
      final decoded = jsonDecode(res.body);
      final data =
          (decoded is Map && decoded['success'] == true
                  ? decoded['data']
                  : decoded)
              as Map<String, dynamic>;
      final access = data['accessToken'] as String?;
      if (access == null) return RefreshOutcome.unavailable;
      // Signed out (or signed in as someone else) while the rotation was on
      // the wire: persisting now would resurrect a session the user ended.
      if (_refreshToken != token) return RefreshOutcome.superseded;
      _accessToken = access;
      _refreshToken = (data['refreshToken'] as String?) ?? token;
      _readClaims(access);
      _clearBackoff();
      await _persist();
      notifyListeners();
      return RefreshOutcome.refreshed;
    } catch (_) {
      return RefreshOutcome.unavailable;
    }
  }

  /// Refresh ahead of expiry so screens never bounce through a 401.
  ///
  /// Returns true when the caller may send the request with the token it has
  /// (a valid token, or a successful refresh). False means the session could
  /// not be confirmed right now — the caller should not sign the user out.
  Future<bool> ensureFreshToken() async {
    if (!isSignedIn || _refreshToken == null) return false;
    final expiry = _accessExpiresAt;
    // No readable `exp` (unusual token): let the 401 path handle it.
    if (expiry == null) return true;
    if (DateTime.now().isBefore(expiry.subtract(const Duration(seconds: 45)))) {
      return true;
    }
    final blocked = _refreshBlockedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return false;

    final outcome = await refreshTokens();
    switch (outcome) {
      case RefreshOutcome.refreshed:
        _clearBackoff();
        return true;
      case RefreshOutcome.rejected:
        await signOut();
        return false;
      case RefreshOutcome.superseded:
        return isSignedIn;
      case RefreshOutcome.unavailable:
        _refreshBlockedUntil = DateTime.now().add(
          Duration(seconds: _refreshBackoffSeconds),
        );
        _refreshBackoffSeconds = (_refreshBackoffSeconds * 2)
            .clamp(2, 60)
            .toInt();
        return false;
    }
  }

  // ── Signed-in devices ────────────────────────────────────────────────────

  /// Fetch this account's live record (`GET /auth/me`) so the profile can show
  /// whether the staff member is active or has been deactivated. Returns false
  /// when the server cannot be reached.
  Future<bool> refreshAccountStatus() async {
    try {
      final raw = await api.get('auth/me');
      if (raw is! Map) return true;
      final current = _staff;
      if (current == null) return true;
      final active = raw['isActive'] != false;
      if (current.isActive == active) return true;
      _staff = current.copyWith(isActive: active);
      await _persist();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<DeviceSession>> loadSessions() async {
    final raw = await api.get('auth/sessions');
    final rows = raw is List
        ? raw
        : raw is Map && raw['data'] is List
        ? raw['data'] as List
        : const [];
    return rows
        .whereType<Map>()
        .map((r) => DeviceSession.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<void> revokeSession(String sessionId) async {
    await api.delete('auth/sessions/$sessionId');
  }

  /// Signs every other device out; returns how many were ended. The caller
  /// keeps working because this device's family is preserved.
  Future<int> revokeOtherSessions() async {
    final data = await api.post('auth/sessions/revoke-others');
    if (data is Map && data['revoked'] is num) {
      return (data['revoked'] as num).toInt();
    }
    return 0;
  }

  void _readClaims(String? token) {
    _accessExpiresAt = null;
    _sessionId = null;
    final claims = _jwtClaims(token);
    if (claims == null) return;
    final exp = claims['exp'];
    if (exp is num) {
      _accessExpiresAt = DateTime.fromMillisecondsSinceEpoch(
        exp.toInt() * 1000,
        isUtc: true,
      );
    }
    final sid = claims['sid'];
    if (sid is String && sid.isNotEmpty) _sessionId = sid;
  }

  void _clearBackoff() {
    _refreshBlockedUntil = null;
    _refreshBackoffSeconds = 2;
  }

  /// Remember the user's appearance choice across launches. `system` follows
  /// the phone's light/dark schedule automatically.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      await _storage.write(key: _kThemeMode, value: mode.name);
    } catch (_) {
      // The theme still applies for this session if secure storage is unavailable.
    }
  }

  /// Switch the branch every subsequent request is scoped to.
  Future<void> switchBranch(Branch branch) async {
    final previous = _activeStoreId;
    _activeStoreId = branch.id;
    _activeStoreName = branch.name;
    await _storage.write(key: _kStore, value: branch.id);
    notifyListeners();
    // Audit trail — best effort, never blocks the switch. The API takes the
    // *target* from the X-Store-Id header, so only the previous branch is sent.
    try {
      await api.post(
        'staff/audit/branch-switch',
        body: {
          if (previous != null && previous != branch.id)
            'fromStoreId': previous,
        },
      );
    } catch (_) {}
  }

  Future<void> signOut() async {
    // The local teardown must never depend on the network. Awaiting the logout
    // POST first deadlocks when the access token is expired: the 401 handler
    // tries to refresh, a rejected refresh re-enters signOut, and the original
    // call never reaches the lines that clear the session.
    final refreshToken = _refreshToken;
    _accessToken = null;
    _refreshToken = null;
    _staff = null;
    _activeStoreId = null;
    _activeStoreName = null;
    _branches = const [];
    _accessExpiresAt = null;
    _sessionId = null;
    _clearBackoff();
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
    await _storage.delete(key: _kStaff);
    await _storage.delete(key: _kStore);
    // Cached GET payloads are scoped to this staff member and branch — clear
    // them so the next sign-in on this device starts from the network.
    // Both stores are cleared *before* notifyListeners so the next user can
    // never sign in while the previous user's cache or drafts are still on
    // disk (a fast sign-out → sign-in used to race the unawaited clears).
    try {
      await api.clearCache();
      // Draft queue is personal to the signed-in user — clear on sign-out.
      await drafts.clear();
      await api.refreshDraftCount();
    } catch (_) {
      // A storage failure must never leave the user stuck in a signed-in shell.
    }
    notifyListeners();
    // Best-effort server revocation, fire-and-forget. Runs after the teardown
    // so a hung or failing request can never block (or re-enter) sign-out.
    if (refreshToken != null) {
      unawaited(
        api
            .post('auth/logout', body: {'refreshToken': refreshToken})
            .catchError((_) {}),
      );
    }
  }

  Future<void> _persist() async {
    if (_accessToken != null) {
      await _storage.write(key: _kAccess, value: _accessToken);
    }
    if (_refreshToken != null) {
      await _storage.write(key: _kRefresh, value: _refreshToken);
    }
    if (_staff != null) {
      await _storage.write(key: _kStaff, value: jsonEncode(_staff!.toJson()));
    }
    if (_activeStoreId != null) {
      await _storage.write(key: _kStore, value: _activeStoreId);
    }
  }

  String? _branchNameFor(String? storeId) {
    if (storeId == null) return null;
    for (final b in _branches) {
      if (b.id == storeId) return b.name;
    }
    return null;
  }
}

/// Reads the claims out of a JWT without any crypto dependency — the signature
/// is verified by the API, the app only needs `exp` and `sid` to plan ahead.
Map<String, dynamic>? _jwtClaims(String? token) {
  if (token == null) return null;
  final parts = token.split('.');
  if (parts.length < 2) return null;
  try {
    final payload = utf8.decode(
      base64Url.decode(base64Url.normalize(parts[1])),
    );
    final decoded = jsonDecode(payload);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } catch (_) {
    return null;
  }
}

/// Local stand-in for `dart:async`'s unawaited, kept explicit for readability.
void unawaited(Future<void> future) {
  future.catchError((_) {});
}
