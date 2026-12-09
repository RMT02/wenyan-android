import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../../constant/wenyan.dart';

/// 表单里内嵌的 Cloudflare Turnstile 人机验证。
///
/// 与网页端保持同样的位置：就在密码输入框下方，作为表单的一部分，而不是弹窗。
/// 验证通过后把令牌交给 [onChanged]；令牌过期或验证失败时会交出 `null`，
/// 提醒外层把已拿到的令牌作废。
///
/// 页面由闻言实例自己托管（`/vite/turnstile.html`），直接按真实 URL 加载：
/// 用 `initialData` 内联的页面没有真实 origin，Turnstile 的跨窗口通信会失败，
/// 永远拿不到令牌。
class WenyanTurnstileField extends StatefulWidget {
  const WenyanTurnstileField({
    super.key,
    required this.siteKey,
    required this.dark,
    required this.onChanged,
  });

  /// 站点密钥只用于兜底判断，实际渲染由服务器上的页面自行读取 /api/meta。
  final String siteKey;

  /// 页面会自动跟随系统主题，这里仅保留调用方语义。
  final bool dark;

  final ValueChanged<String?> onChanged;

  @override
  State<WenyanTurnstileField> createState() => _WenyanTurnstileFieldState();
}

class _WenyanTurnstileFieldState extends State<WenyanTurnstileField> {
  /// Turnstile 标准组件高 65，留出一点余量避免被裁掉。
  static const _initialHeight = 78.0;
  static const _minHeight = 56.0;
  static const _maxHeight = 220.0;

  double _height = _initialHeight;
  int _generation = 0;
  String? _errorText;

  void _reportHeight(double height) {
    final next = height.clamp(_minHeight, _maxHeight).toDouble();
    if (!mounted || (next - _height).abs() < 0.5) return;
    setState(() => _height = next);
  }

  void _reportError(String reason) {
    if (!mounted) return;
    if (reason == 'expired') {
      widget.onChanged(null);
      return;
    }
    widget.onChanged(null);
    setState(() => _errorText = '人机验证加载失败，请点「重试」。');
  }

  void _retry() {
    setState(() {
      _errorText = null;
      _generation++;
    });
  }

  Object? _firstArgument(List<dynamic> arguments) =>
      arguments.isEmpty ? null : arguments.first;

  @override
  Widget build(BuildContext context) {
    final errorText = _errorText;
    if (errorText != null) {
      return SizedBox(
        height: _height,
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 18, color: Theme.of(context).hintColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                errorText,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(onPressed: _retry, child: const Text('重试')),
          ],
        ),
      );
    }
    return SizedBox(
      height: _height,
      child: InAppWebView(
        key: ValueKey<int>(_generation),
        initialUrlRequest: URLRequest(url: WebUri(wenyanTurnstilePageUrl.toString())),
        initialSettings: InAppWebViewSettings(
          transparentBackground: true,
          javaScriptEnabled: true,
          domStorageEnabled: true,
          supportZoom: false,
          disableContextMenu: true,
          verticalScrollBarEnabled: false,
          horizontalScrollBarEnabled: false,
          thirdPartyCookiesEnabled: true,
          userAgent:
              'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Mobile Safari/537.36',
        ),
        onWebViewCreated: (controller) {
          controller.addJavaScriptHandler(
            handlerName: 'wenyanTurnstileToken',
            callback: (arguments) {
              final token = _firstArgument(arguments);
              if (token is String && token.isNotEmpty) {
                if (mounted && _errorText != null) {
                  setState(() => _errorText = null);
                }
                widget.onChanged(token);
              }
              return null;
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'wenyanTurnstileHeight',
            callback: (arguments) {
              final value = _firstArgument(arguments);
              if (value is num) _reportHeight(value.toDouble());
              return null;
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'wenyanTurnstileError',
            callback: (arguments) {
              final value = _firstArgument(arguments);
              _reportError(value is String ? value : 'error');
              return null;
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'wenyanTurnstileExpired',
            callback: (arguments) {
              widget.onChanged(null);
              return null;
            },
          );
        },
      ),
    );
  }
}
