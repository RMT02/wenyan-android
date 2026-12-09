import 'package:dio/dio.dart';

import '../constant/wenyan.dart';

/// 闻言账户的登录结果。
typedef WenyanSession = ({String token, String userId, String username});

/// 登录 / 注册失败时抛出的异常，[message] 可直接展示给用户。
class const WenyanAuthException(
  /// 展示给用户的提示文案。
  final String message, {

  /// 服务器返回的错误码（若有）。
  final String? code,
}) implements Exception {
  @override
  String toString() => message;
}

/// 表示已进入「邮箱确认」流程，需要用户填写邮件里的验证码。
class const WenyanEmailVerificationRequired() implements Exception;

/// 服务器要求（或未通过）人机验证，需要先取得令牌再重试。
class const WenyanCaptchaRequiredException() implements Exception;

/// 闻言实例的公开配置（`/api/meta`）里，登录 / 注册页真正用到的那部分。
///
/// 网页端的注册流程会先让用户逐条同意「服务器规则」「服务条款 / 隐私政策」
/// 「注意事项」，再把 Turnstile 摆到密码框下方，这里的数据就是为了复刻那套
/// 流程；字段缺失时一律按「不要求」处理，避免把用户卡死。
class WenyanInstanceMeta {
  const WenyanInstanceMeta({
    required this.turnstileEnabled,
    required this.turnstileSiteKey,
    required this.serverRules,
    required this.tosUrl,
    required this.privacyPolicyUrl,
    required this.emailRequiredForSignup,
    required this.disableRegistration,
  });

  /// 取不到配置时的兜底值：不要求人机验证，也不显示任何需要同意的条款。
  const WenyanInstanceMeta.empty()
    : turnstileEnabled = false,
      turnstileSiteKey = '',
      serverRules = const <String>[],
      tosUrl = null,
      privacyPolicyUrl = null,
      emailRequiredForSignup = false,
      disableRegistration = false;

  factory WenyanInstanceMeta.fromJson(final Map<String, dynamic> json) {
    final siteKey = json['turnstileSiteKey'];
    final rules = json['serverRules'];
    return WenyanInstanceMeta(
      turnstileEnabled:
          json['enableTurnstile'] == true &&
          siteKey is String &&
          siteKey.isNotEmpty,
      turnstileSiteKey: siteKey is String ? siteKey : '',
      serverRules: rules is List
          ? rules.whereType<String>().toList(growable: false)
          : const <String>[],
      tosUrl: _nonEmptyString(json['tosUrl']),
      privacyPolicyUrl: _nonEmptyString(json['privacyPolicyUrl']),
      emailRequiredForSignup: json['emailRequiredForSignup'] == true,
      disableRegistration: json['disableRegistration'] == true,
    );
  }

  /// 站点启用了人机验证。
  final bool turnstileEnabled;

  /// Turnstile 站点密钥（公开值）。
  final String turnstileSiteKey;

  /// 服务器规则，内容是 HTML 片段。
  final List<String> serverRules;

  /// 服务条款 / 隐私政策地址。
  final String? tosUrl;
  final String? privacyPolicyUrl;

  /// 注册是否强制填写邮箱、是否关闭了注册。
  final bool emailRequiredForSignup;
  final bool disableRegistration;

  /// 需要同意「服务条款 / 隐私政策」中至少一项。
  bool get requiresPolicies => tosUrl != null || privacyPolicyUrl != null;

  /// 需要同意服务器规则。
  bool get requiresServerRules => serverRules.isNotEmpty;

  /// HTTP 上的字段可能是 `""`，这里统一收敛成 `null`。
  static String? _nonEmptyString(final Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  /// 后端已经明确要求人机验证、但这次没取到站点密钥时，补一个可用的密钥。
  WenyanInstanceMeta withTurnstileRequired({
    required final String fallbackSiteKey,
  }) {
    if (turnstileEnabled && turnstileSiteKey.isNotEmpty) return this;
    return WenyanInstanceMeta(
      turnstileEnabled: true,
      turnstileSiteKey: turnstileSiteKey.isNotEmpty
          ? turnstileSiteKey
          : fallbackSiteKey,
      serverRules: serverRules,
      tosUrl: tosUrl,
      privacyPolicyUrl: privacyPolicyUrl,
      emailRequiredForSignup: emailRequiredForSignup,
      disableRegistration: disableRegistration,
    );
  }
}

/// 进程内缓存的实例配置，`null` 表示还没问过服务器。
WenyanInstanceMeta? _metaCache;

/// 进程内缓存的人机验证开关，`null` 表示还没被后端要求过。
bool? _turnstileEnabledCache;

/// 直接调用闻言后端的 `signin-flow` / `signup` / `signup-pending` 接口。
///
/// 不走 MiAuth 的浏览器往返，用户名 + 密码即可在应用内完成登录；
/// `/api/signin-flow` 返回的 `i` 是 Misskey 的原生用户令牌（16 位），
/// 可直接用于后续所有 API 认证。
class const WenyanAuthRepository(final Dio _dio) {
  Uri _endpoint(List<String> segments) =>
      wenyanServerUrl.replace(pathSegments: segments);

  /// 用用户名和密码登录。
  ///
  /// 站点启用了 Cloudflare Turnstile 时，必须带上 [turnstileResponse]，
  /// 否则后端会以 400 `CaptchaError` 拒绝。
  Future<WenyanSession> signin({
    required String username,
    required String password,
    String? turnstileResponse,
  }) async {
    final response = await _post(
      ['api', 'signin-flow'],
      {
        'username': username,
        'password': password,
        if (turnstileResponse != null && turnstileResponse.isNotEmpty)
          'turnstile-response': turnstileResponse,
      },
    );
    final data = response.data ?? const <String, dynamic>{};
    if (data['finished'] == true) {
      // signin-flow 的响应只有 `finished` / `id` / `i`，不带用户名，
      // 这里用调用方传入的用户名兜底。
      return _sessionFrom(data, fallbackUsername: username);
    }
    final next = data['next'];
    if (next == 'totp' || next == 'password') {
      throw const WenyanAuthException('该账户启用了两步验证，暂不支持在应用内登录。');
    }
    if (next == 'passkey') {
      throw const WenyanAuthException('该账户需要使用密钥（Passkey）登录。');
    }
    if (next == 'captcha') {
      // 密码正确但还需人机验证：提示后由界面侧补令牌重试。
      throw const WenyanCaptchaRequiredException();
    }
    throw const WenyanAuthException('登录失败，请重试。');
  }

  /// 注册新账户。若服务器不要求邮箱确认，会直接返回令牌。
  ///
  /// 若服务器要求邮箱确认，则抛出 [WenyanEmailVerificationRequired]，
  /// 此时应让用户填写验证码并调用 [signupPending]。
  Future<WenyanSession> signup({
    required String username,
    required String password,
    String? emailAddress,
    String? turnstileResponse,
  }) async {
    final response = await _post(
      ['api', 'signup'],
      {
        'username': username,
        'password': password,
        if (emailAddress != null && emailAddress.isNotEmpty)
          'emailAddress': emailAddress,
        if (turnstileResponse != null && turnstileResponse.isNotEmpty)
          'turnstile-response': turnstileResponse,
      },
    );
    if (response.statusCode == 204) {
      throw const WenyanEmailVerificationRequired();
    }
    final data = response.data ?? const <String, dynamic>{};
    return _sessionFrom(data);
  }

  /// 用邮件中的验证码完成注册。
  Future<WenyanSession> signupPending({required String code}) async {
    final response = await _post(['api', 'signup-pending'], {'code': code});
    final data = response.data ?? const <String, dynamic>{};
    return _sessionFrom(data);
  }

  /// 读取实例配置：人机验证开关 / 站点密钥 / 服务器规则 / 条款地址。
  ///
  /// 结果缓存在进程内，登录 / 注册页可以放心地在打开时问一次。
  /// 取不到配置时按「什么都不要求」处理：真需要验证的话后端会回
  /// `CaptchaError`，界面侧还有一次兜底机会（见 [withTurnstileRequired]）。
  Future<WenyanInstanceMeta> instanceMeta({bool refresh = false}) async {
    final cached = _metaCache;
    if (!refresh && cached != null) return _withCaptchaOverride(cached);
    try {
      final response = await _post(['api', 'meta'], const <String, dynamic>{});
      final data = response.data ?? const <String, dynamic>{};
      final meta = WenyanInstanceMeta.fromJson(data);
      _metaCache = meta;
      return _withCaptchaOverride(meta);
    } catch (_) {
      return _withCaptchaOverride(cached ?? const WenyanInstanceMeta.empty());
    }
  }

  /// 后端已经拒绝过人机验证时，即使配置里没开也把组件显示出来。
  WenyanInstanceMeta _withCaptchaOverride(WenyanInstanceMeta meta) {
    if (_turnstileEnabledCache != true) return meta;
    return meta.withTurnstileRequired(
      fallbackSiteKey: wenyanTurnstileFallbackSiteKey,
    );
  }

  WenyanSession _sessionFrom(
    Map<String, dynamic> data, {
    String? fallbackUsername,
  }) {
    // `/signin-flow` 与 `/signup-pending` 返回字段为 `i`，
    // 而免邮箱确认的 `/signup` 返回的是 `token`。
    final token = data['i'] ?? data['token'];
    final id = data['id'];
    final username = data['username'];
    if (token is! String || token.isEmpty || id is! String) {
      throw const WenyanAuthException('服务器返回了异常数据，请稍后重试。');
    }
    final resolvedUsername = switch (username) {
      final String name when name.isNotEmpty => name,
      _ => fallbackUsername ?? '',
    };
    return (token: token, userId: id, username: resolvedUsername);
  }

  Future<Response<Map<String, dynamic>>> _post(
    List<String> segments,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _dio.postUri<Map<String, dynamic>>(
        _endpoint(segments),
        data: body,
        options: Options(
          contentType: Headers.jsonContentType,
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 20),
        ),
      );
      final status = response.statusCode ?? 0;
      if (status >= 200 && status < 300) return response;
      if (_isCaptchaFailure(response)) {
        // 人机验证没通过：单独抛，界面侧据此重新走一次验证。
        _turnstileEnabledCache = true;
        throw const WenyanCaptchaRequiredException();
      }
      throw _errorFrom(response);
    } on DioException catch (e) {
      throw _networkErrorFrom(e);
    }
  }

  /// 识别「人机验证未通过」。
  ///
  /// 后端把 `CaptchaError` 直接塞进 400 的 `message`，形如
  /// `CaptchaError: turnstile-failed: no response provided`，没有结构化错误码。
  bool _isCaptchaFailure(Response<Map<String, dynamic>> response) {
    if ((response.statusCode ?? 0) != 400) return false;
    final message = response.data?['message'];
    if (message is! String) return false;
    final lower = message.toLowerCase();
    return lower.contains('captcha') && lower.contains('fail');
  }

  WenyanAuthException _errorFrom(Response<Map<String, dynamic>> response) {
    final status = response.statusCode ?? 0;
    final error = response.data?['error'];
    final code = error is Map ? error['code'] as String? : null;
    final id = error is Map ? error['id'] as String? : null;
    if (status == 429) {
      return const WenyanAuthException('尝试次数过多，请稍后再试。');
    }
    switch (code) {
      case 'DUPLICATED_USERNAME':
        return const WenyanAuthException('该用户名已被使用。');
      case 'USED_USERNAME':
        return const WenyanAuthException('该用户名曾被使用过，无法再次使用。');
      case 'DENIED_USERNAME':
        return const WenyanAuthException('该用户名不可用。');
      case 'INVALID_USERNAME':
        return const WenyanAuthException('用户名格式不正确，只能使用字母、数字和下划线。');
      case 'INVALID_PASSWORD':
        return const WenyanAuthException('密码太短或格式不正确。');
      case 'EXPIRED':
        return const WenyanAuthException('验证码已过期，请重新注册。');
    }
    switch (id) {
      case '932c904e-9460-45b7-9ce6-7ed33be7eb2c':
        return const WenyanAuthException('用户名或密码错误。');
      case '6cc579cc-885d-43d8-95c2-b8c7fc963280':
        return const WenyanAuthException('该用户不存在。');
      case 'e03a5f46-d309-4865-9b69-56282d94e1eb':
        return const WenyanAuthException('该账户已被冻结。');
      case '22d05606-fbcf-421a-a2db-b32610dcfd1b':
        return const WenyanAuthException('尝试次数过多，请稍后再试。');
    }
    if (status == 400) {
      return const WenyanAuthException('填写内容有误，请检查邮箱与用户名。');
    }
    return WenyanAuthException('认证失败（HTTP $status）');
  }

  WenyanAuthException _networkErrorFrom(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const WenyanAuthException('连接服务器超时，请检查网络后重试。');
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return const WenyanAuthException('无法连接闻言服务器，请检查网络。');
      default:
        return WenyanAuthException('网络异常（${e.type.name}），请稍后重试。');
    }
  }
}
