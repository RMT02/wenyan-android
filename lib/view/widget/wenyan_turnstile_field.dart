import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../../constant/wenyan.dart';

/// 表单里内嵌的 Cloudflare Turnstile 人机验证。
///
/// 与网页端保持同样的位置：就在密码输入框下方，作为表单的一部分，
/// 而不是弹窗。验证通过后把令牌交给 [onChanged]；令牌过期或验证失败时
/// 交了 `null`，提醒外层把已拿到的令牌作废。
///
/// 页面完全内嵌（不依赖服务器上的静态文件），但 baseUrl 指向闻言实例，
/// 这样 Cloudflare 的域名校验才会通过。
class WenyanTurnstileField extends StatefulWidget {
  const WenyanTurnstileField({
    super.key,
    required this.siteKey,
    required this.dark,
    required this.onChanged,
  });

  final String siteKey;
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
        initialData: InAppWebViewInitialData(
          data: _html(
            siteKey: widget.siteKey.isEmpty
                ? wenyanTurnstileFallbackSiteKey
                : widget.siteKey,
            theme: widget.dark ? 'dark' : 'light',
          ),
          baseUrl: WebUri.uri(wenyanTurnstileBaseUrl),
        ),
        initialSettings: InAppWebViewSettings(
          transparentBackground: true,
          javaScriptEnabled: true,
          domStorageEnabled: true,
          supportZoom: false,
          disableContextMenu: true,
          verticalScrollBarEnabled: false,
          horizontalScrollBarEnabled: false,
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

/// Turnstile 的内嵌页面：透明背景、宽度自适应，测得高度后回报给 Flutter。
///
/// 注意这段 HTML 里只允许出现 ASCII 字符，避免 `loadDataWithBaseURL`
/// 未指定编码时出现乱码；中文文案一律放在 Dart 侧。
String _html({required String siteKey, required String theme}) {
  return '''
<!doctype html>
<html><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
html,body{margin:0;padding:0;height:100%;background:transparent;overflow:hidden}
body{display:flex;align-items:center;justify-content:center;font:13px system-ui,sans-serif}
#w{width:100%}
</style></head>
<body><div id="w"></div>
<script>
(function(){
  var sitekey='$siteKey';
  var theme='$theme';
  function call(n,v){try{if(window.flutter_inappwebview&&window.flutter_inappwebview.callHandler){window.flutter_inappwebview.callHandler(n,v);}}catch(e){}}
  function measure(){var el=document.getElementById('w');if(!el){return;}var h=Math.ceil(el.getBoundingClientRect().height);if(h>0){call('wenyanTurnstileHeight',h);}}
  window.wenyanOnload=function(){
    try{
      window.turnstile.render('#w',{
        sitekey:sitekey,
        theme:theme,
        language:'zh-cn',
        size:'flexible',
        callback:function(t){if(!t){return;}call('wenyanTurnstileToken',t);setTimeout(measure,80);},
        'error-callback':function(c){call('wenyanTurnstileError',String(c||'error'));setTimeout(measure,80);return true;},
        'expired-callback':function(){call('wenyanTurnstileExpired','expired');}
      });
      setTimeout(measure,150);
    }catch(e){call('wenyanTurnstileError','render-failed');}
  };
  var s=document.createElement('script');
  s.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=wenyanOnload&hl=zh-cn';
  s.async=true;
  s.defer=true;
  s.onerror=function(){call('wenyanTurnstileError','script-load-failed');};
  document.head.appendChild(s);
})();
</script>
</body></html>
''';
}
