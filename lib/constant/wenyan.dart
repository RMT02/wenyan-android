import 'dart:ui';

/// 闻言（Wenyan）实例的固定信息。
///
/// 服务器地址以 XOR 混淆后内置，客户端不向用户暴露服务器选择界面。
const _wenyanServerUrlKey = <int>[
  0x57, 0x65, 0x6e, 0x79, 0x61, 0x6e, 0x32, 0x30, 0x32, 0x30, //
];

const _wenyanServerUrlData = <int>[
  0x3f, 0x11, 0x1a, 0x09, 0x12, 0x54, 0x1d, 0x1f, 0x5f, 0x59, 0x24, 0x16, //
  0x05, 0x1c, 0x18, 0x40, 0x02, 0x02, 0x02, 0x02, 0x67, 0x5c, 0x40, 0x01, //
  0x18, 0x14,
];

/// 解密后的服务器地址。
String get wenyanServerUrlString => String.fromCharCodes(
  List<int>.generate(
    _wenyanServerUrlData.length,
    (i) =>
        _wenyanServerUrlData[i] ^
        _wenyanServerUrlKey[i % _wenyanServerUrlKey.length],
  ),
);

/// 闻言服务器地址。
final Uri wenyanServerUrl = Uri.parse(wenyanServerUrlString);

/// 内嵌人机验证页面使用的虚拟源地址。
///
/// Cloudflare Turnstile 会校验调用页的域名，而用 `initialData` 加载的内嵌页面
/// 默认只有 `about:blank`。把 baseUrl 设成站点自身路径，页面 origin 就是闻言
/// 实例，域名校验才能通过；也正因如此，组件不必依赖服务器上的任何静态文件。
Uri get wenyanTurnstileBaseUrl =>
    wenyanServerUrl.replace(pathSegments: const ['vite', '']);

/// 拿不到站点密钥时兜底用的 Turnstile 站点密钥（公开值，不是机密）。
const wenyanTurnstileFallbackSiteKey = '0x4AAAAAAGnwyNpYlytK33Pp';

/// 注册前必须阅读的「注意事项」页面，与网页端指向同一地址。
final Uri wenyanSignupNotesUrl = Uri.parse(
  'https://rmt02.github.io/servercepage/notes.html',
);

/// 应用名称。
const wenyanAppName = '闻言';

/// 闻言品牌色。
const wenyanColor = Color(0xff8ec621);
