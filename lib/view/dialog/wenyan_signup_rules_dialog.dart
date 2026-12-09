import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../constant/wenyan.dart';
import '../../repository/wenyan_auth_repository.dart';
import '../../util/launch_url.dart';

/// 注册前的「确认条款」步骤，与网页端的注册弹窗保持一致：
/// 先逐条同意「服务器规则」「服务条款 / 隐私政策」「注意事项」，才进入填写表单。
///
/// 返回 `true` 表示三项都同意了，可以继续注册；`false` 表示用户放弃。
Future<bool> showWenyanSignupRulesDialog(
  BuildContext context, {
  required WidgetRef ref,
  required WenyanInstanceMeta meta,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => _WenyanSignupRulesDialog(meta: meta, ref: ref),
  );
  return result ?? false;
}

class _WenyanSignupRulesDialog extends StatefulWidget {
  const _WenyanSignupRulesDialog({required this.meta, required this.ref});

  final WenyanInstanceMeta meta;
  final WidgetRef ref;

  @override
  State<_WenyanSignupRulesDialog> createState() =>
      _WenyanSignupRulesDialogState();
}

class _WenyanSignupRulesDialogState extends State<_WenyanSignupRulesDialog> {
  bool _agreedServerRules = false;
  bool _agreedPolicies = false;
  bool _agreedNotes = false;

  bool get _agreed =>
      (!widget.meta.requiresServerRules || _agreedServerRules) &&
      (!widget.meta.requiresPolicies || _agreedPolicies) &&
      _agreedNotes;

  String get _policiesLabel {
    final hasTos = widget.meta.tosUrl != null;
    final hasPrivacy = widget.meta.privacyPolicyUrl != null;
    if (hasTos && hasPrivacy) return '服务条款与隐私政策';
    if (hasTos) return '服务条款';
    if (hasPrivacy) return '隐私政策';
    return '服务条款';
  }

  void _open(String? url) {
    if (url == null) return;
    unawaited(launchUrl(widget.ref, Uri.parse(url)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('注册前确认'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '请先阅读以下内容并全部同意，才能注册闻言账户。',
                style: theme.textTheme.bodySmall,
              ),
              if (widget.meta.disableRegistration) ...[
                const SizedBox(height: 12),
                Text(
                  '本站当前需要邀请码才能注册，若在这里注册失败，请到网页端完成。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              if (widget.meta.requiresServerRules) ...[
                const SizedBox(height: 16),
                Text('服务器规则', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                for (final (index, rule) in widget.meta.serverRules.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('${index + 1}. ${_plainText(rule)}'),
                  ),
                CheckboxListTile(
                  value: _agreedServerRules,
                  onChanged: (value) =>
                      setState(() => _agreedServerRules = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: Text('我已仔细阅读并同意服务器规则'),
                ),
              ],
              if (widget.meta.requiresPolicies) ...[
                const SizedBox(height: 8),
                Text(_policiesLabel, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                if (widget.meta.tosUrl != null)
                  TextButton.icon(
                    onPressed: () => _open(widget.meta.tosUrl),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('服务条款'),
                  ),
                if (widget.meta.privacyPolicyUrl != null)
                  TextButton.icon(
                    onPressed: () => _open(widget.meta.privacyPolicyUrl),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('隐私政策'),
                  ),
                CheckboxListTile(
                  value: _agreedPolicies,
                  onChanged: (value) =>
                      setState(() => _agreedPolicies = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: Text('我已仔细阅读并同意$_policiesLabel'),
                ),
              ],
              const SizedBox(height: 8),
              Text('创建账户前的注意事项', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: () => _open(wenyanSignupNotesUrl.toString()),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('创建账户前的注意事项'),
              ),
              CheckboxListTile(
                value: _agreedNotes,
                onChanged: (value) =>
                    setState(() => _agreedNotes = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text('我已仔细阅读并同意注意事项'),
              ),
              if (!_agreed) ...[
                const SizedBox(height: 4),
                Text(
                  '请同意以上全部内容后继续。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.hintColor,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _agreed ? () => Navigator.of(context).pop(true) : null,
          child: const Text('继续'),
        ),
      ],
    );
  }
}

/// 把服务端规则里的 HTML 片段转成纯文本（网页端是 `v-html`，这里只取文字）。
String _plainText(String html) {
  final withBreaks = html.replaceAll(RegExp('<br\\s*/?>'), '\n');
  final withoutTags = withBreaks.replaceAll(RegExp('<[^>]+>'), '');
  return withoutTags
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .trim();
}
