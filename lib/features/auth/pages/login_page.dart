import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/network/server_route_scope.dart';
import '../../../core/utils/server_url_security.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../providers/auth_provider.dart';
import '../../settings/pages/theme_settings_page.dart';

enum _LoginAuthMode { password, apiKey }

/// Applies or replaces the HTTP/HTTPS scheme prefix on [rawUrl].
String applyServerUrlScheme(String rawUrl, String scheme) {
  final normalizedScheme = scheme.toLowerCase();
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return '$normalizedScheme://';

  final existingScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');
  if (existingScheme.hasMatch(trimmed)) {
    return trimmed.replaceFirst(existingScheme, '$normalizedScheme://');
  }
  return '$normalizedScheme://$trimmed';
}

/// Toggles [port] on [rawUrl], returning the updated text and caret offset.
TextEditingValue toggleServerUrlPort(String rawUrl, int port) {
  final trimmed = rawUrl.trim();
  final portToken = ':$port';

  if (trimmed.isEmpty) {
    const prefix = 'http://';
    return TextEditingValue(
      text: '$prefix$portToken',
      selection: const TextSelection.collapsed(offset: prefix.length),
    );
  }

  final schemeOnlyPlaceholder = RegExp(
    r'^(https?://)(?::(\d+))?$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (schemeOnlyPlaceholder != null) {
    final prefix = schemeOnlyPlaceholder.group(1)!;
    final currentPort = schemeOnlyPlaceholder.group(2);
    if (currentPort == '$port') {
      return TextEditingValue(
        text: prefix,
        selection: TextSelection.collapsed(offset: prefix.length),
      );
    }
    return TextEditingValue(
      text: '$prefix$portToken',
      selection: TextSelection.collapsed(offset: prefix.length),
    );
  }

  final match = RegExp(
    r'^(https?://)?(\[[^\]]+\]|[^/?#:]+)(?::(\d+))?(.*)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (match == null) {
    final next = '$trimmed$portToken';
    return TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  final scheme = match.group(1) ?? '';
  final host = match.group(2)!;
  final currentPort = match.group(3);
  final rest = match.group(4) ?? '';
  final next = currentPort == '$port'
      ? '$scheme$host$rest'
      : '$scheme$host$portToken$rest';
  return TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: next.length),
  );
}

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.isAddingLibrary = false});

  final bool isAddingLibrary;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _serverUrlController = TextEditingController();
  final _libraryNameController = TextEditingController();
  final _addressLabelController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _apiKeyController = TextEditingController();

  final _serverUrlFocusNode = FocusNode();
  final _usernameFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _apiKeyFocusNode = FocusNode();

  _LoginAuthMode _authMode = _LoginAuthMode.password;
  bool _showPassword = false;
  bool _showApiKey = false;
  bool _showOptionalFields = false;

  ServerCapabilities? _serverCapabilities;
  String? _probedUrl;
  String? _probeError;
  String? _inlineAuthError;
  bool _isDetecting = false;
  int _probeGeneration = 0;
  String? _confirmedInsecureHttpUrl;

  @override
  void initState() {
    super.initState();
    _serverUrlController.addListener(_handleServerUrlChanged);
    _libraryNameController.addListener(_handleOptionalSummaryChanged);
    _addressLabelController.addListener(_handleOptionalSummaryChanged);
    _serverUrlFocusNode.addListener(_handleServerUrlFocusChange);
  }

  @override
  void dispose() {
    _serverUrlController.removeListener(_handleServerUrlChanged);
    _libraryNameController.removeListener(_handleOptionalSummaryChanged);
    _addressLabelController.removeListener(_handleOptionalSummaryChanged);
    _serverUrlFocusNode.removeListener(_handleServerUrlFocusChange);
    _serverUrlController.dispose();
    _libraryNameController.dispose();
    _addressLabelController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _apiKeyController.dispose();
    _serverUrlFocusNode.dispose();
    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    _apiKeyFocusNode.dispose();
    super.dispose();
  }

  String get _normalizedServerUrl =>
      _serverUrlController.text.trim().replaceFirst(RegExp(r'/+$'), '');

  String? get _activeScheme {
    final lower = _serverUrlController.text.trim().toLowerCase();
    if (lower.startsWith('https://')) return 'https';
    if (lower.startsWith('http://')) return 'http';
    return null;
  }

  bool get _hasPort4533 {
    final trimmed = _serverUrlController.text.trim();
    if (RegExp(r'^https?://:4533$', caseSensitive: false).hasMatch(trimmed)) {
      return true;
    }
    final uri = Uri.tryParse(
      _activeScheme == null ? 'http://$trimmed' : trimmed,
    );
    return uri != null && uri.hasPort && uri.port == 4533;
  }

  void _handleServerUrlChanged() {
    if (!mounted) return;
    final current = _normalizedServerUrl;
    setState(() {
      _inlineAuthError = null;
      if (_probedUrl != null && _probedUrl != current) {
        _probeGeneration++;
        _isDetecting = false;
        _serverCapabilities = null;
        _probeError = null;
        _probedUrl = null;
      }
    });
  }

  void _handleOptionalSummaryChanged() {
    if (mounted) setState(() {});
  }

  void _handleServerUrlFocusChange() {
    if (_serverUrlFocusNode.hasFocus) return;
    final url = _normalizedServerUrl;
    if (url.isEmpty ||
        !isSupportedServerUrl(url) ||
        isInsecureHttpUrl(url) ||
        _isDetecting ||
        _probedUrl == url) {
      return;
    }
    _probeServer(userInitiated: false);
  }

  void _applyScheme(String scheme) {
    EchoHaptics.play(context, EchoHaptic.selection);
    final updated = applyServerUrlScheme(_serverUrlController.text, scheme);
    _serverUrlController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: updated.length),
    );
    _serverUrlFocusNode.requestFocus();
  }

  void _toggleDefaultPort() {
    EchoHaptics.play(context, EchoHaptic.selection);
    _serverUrlController.value = toggleServerUrlPort(
      _serverUrlController.text,
      4533,
    );
    _serverUrlFocusNode.requestFocus();
  }

  Future<void> _pasteServerUrl() async {
    EchoHaptics.play(context, EchoHaptic.control);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final pasted = data?.text?.trim() ?? '';
    if (pasted.isEmpty) {
      showEchoMessage(context, '剪贴板中没有可用地址', kind: EchoMessageKind.info);
      return;
    }
    _serverUrlController.value = TextEditingValue(
      text: pasted,
      selection: TextSelection.collapsed(offset: pasted.length),
    );
    if (isSupportedServerUrl(pasted) && !isInsecureHttpUrl(pasted)) {
      _probeServer(userInitiated: false);
    }
  }

  void _clearServerUrl() {
    EchoHaptics.play(context, EchoHaptic.control);
    _serverUrlController.clear();
    _serverUrlFocusNode.requestFocus();
  }

  Future<void> _probeServer({required bool userInitiated}) async {
    final url = _normalizedServerUrl;
    if (url.isEmpty) {
      if (userInitiated) {
        _formKey.currentState?.validate();
        _serverUrlFocusNode.requestFocus();
      }
      return;
    }
    if (!isSupportedServerUrl(url)) {
      if (userInitiated) {
        _formKey.currentState?.validate();
        _serverUrlFocusNode.requestFocus();
      }
      return;
    }
    if (userInitiated && !await _confirmInsecureHttpIfNeeded(url)) return;

    final generation = ++_probeGeneration;
    setState(() {
      _isDetecting = true;
      _probeError = null;
      _probedUrl = url;
    });

    try {
      final repository = ref.read(authRepositoryProvider);
      final capabilities = await repository.detectServerCapabilities(url);
      if (!mounted || generation != _probeGeneration) return;
      setState(() {
        _serverCapabilities = capabilities;
        _isDetecting = false;
        _probeError = null;
      });
    } catch (_) {
      if (!mounted || generation != _probeGeneration) return;
      setState(() {
        _serverCapabilities = null;
        _isDetecting = false;
        _probeError = '无法连接到服务器，请检查协议、地址或端口';
      });
      if (userInitiated) {
        _showError('无法连接到服务器，请检查地址是否正确');
      }
    }
  }

  Future<void> _login() async {
    setState(() => _inlineAuthError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final serverUrl = _normalizedServerUrl;
    if (!await _confirmInsecureHttpIfNeeded(serverUrl)) return;

    final authNotifier = ref.read(authStateProvider.notifier);
    final username = _usernameController.text.trim();
    final libraryName = _libraryNameController.text.trim();
    final addressLabel = _addressLabelController.text.trim();

    final success = _authMode == _LoginAuthMode.apiKey
        ? await authNotifier.loginWithApiKey(
            serverUrl: serverUrl,
            username: username,
            apiKey: _apiKeyController.text.trim(),
            libraryName: libraryName,
            addressLabel: addressLabel,
          )
        : await authNotifier.loginWithPassword(
            serverUrl: serverUrl,
            username: username,
            password: _passwordController.text,
            libraryName: libraryName,
            addressLabel: addressLabel,
          );

    if (!mounted) return;
    if (success) {
      TextInput.finishAutofillContext();
      GoRouter.maybeOf(context)?.go('/home');
    }
  }

  Future<bool> _confirmInsecureHttpIfNeeded(String serverUrl) async {
    if (!isInsecureHttpUrl(serverUrl)) return true;
    if (_confirmedInsecureHttpUrl == serverUrl) return true;

    final confirmed = await showEchoBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      diagnosticName: 'confirm_insecure_http_login',
      builder: (sheetContext) => EchoBottomSheet(
        title: 'HTTP 连接不安全',
        subtitle: serverUrl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'HTTP 不会加密传输。密码、API Key、令牌以及媒体请求都可能被同一网络中的其他人窃听或篡改。'
              '仅当你信任当前网络和该服务器时才继续。',
              style: sheetContext.echoTypography.body.copyWith(
                color: sheetContext.echoColors.muted,
              ),
            ),
            SizedBox(height: sheetContext.echoSpacing.lg),
            EchoButton.destructive(
              label: '仍然继续',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
            SizedBox(height: sheetContext.echoSpacing.xs),
            EchoButton.ghost(
              label: '取消',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) _confirmedInsecureHttpUrl = serverUrl;
    return confirmed == true;
  }

  void _openAppearanceSettings() {
    Navigator.of(context).push<void>(
      EchoPageRoute<void>(
        context: context,
        builder: (_) => const ThemeSettingsPage(),
      ),
    );
  }

  Future<void> _showConnectionGuideSheet() async {
    await showEchoBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      diagnosticName: 'server_connection_guide',
      builder: (sheetContext) => EchoBottomSheet(
        title: '连接说明',
        subtitle: 'Echoes 支持所有兼容 Subsonic REST API (v1.16.1) 的自建音乐服务端。',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: const <Widget>[
              _GuideItem(
                icon: AppIcons.router,
                title: '服务器地址格式',
                description:
                    '公网反代请使用 https://music.example.com；家庭局域网常见地址如 http://192.168.1.10:4533（Navidrome 默认端口为 4533）。',
              ),
              _GuideItem(
                icon: AppIcons.key,
                title: '密码与 API Key 认证',
                description:
                    '密码模式采用 Subsonic Token + Salt 摘要验证，不传输明文密码；新版 Navidrome 等 OpenSubsonic 服务还可直接使用 API Key。',
              ),
              _GuideItem(
                icon: AppIcons.route,
                title: '多线路与自动回退',
                description: '首次只需填写一条可用地址。进入首页后点击顶栏连接胶囊，即可继续添加内外网备用线路并自动测速切换。',
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    showEchoMessage(context, message, kind: EchoMessageKind.error);
  }

  bool _canPopRoute(BuildContext context) =>
      GoRouter.maybeOf(context)?.canPop() ??
      Navigator.maybeOf(context)?.canPop() ??
      false;

  void _popRoute(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
      return;
    }
    Navigator.maybePop(context);
  }

  String? _serverUrlHelperText() {
    final url = _normalizedServerUrl;
    if (_activeScheme == 'http') {
      final scope = serverRouteScope(url);
      if (scope == '内网') {
        return '局域网 HTTP 明文连接，请确认当前网络可信。';
      }
      return 'HTTP 未加密传输；公网访问建议切换为 HTTPS。';
    }
    return null;
  }

  String? _validateServerUrl(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '请输入服务器地址';
    }
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(trimmed)) {
      return '请输入完整的 URL（包括 http:// 或 https://）';
    }
    if (!isSupportedServerUrl(trimmed)) {
      return '请输入有效的服务器地址（包括 http:// 或 https://）';
    }
    return null;
  }

  String _optionalSummaryText() {
    final lib = _libraryNameController.text.trim();
    final route = _addressLabelController.text.trim();
    if (lib.isEmpty && route.isEmpty) {
      return '默认自动命名';
    }
    return <String>[
      if (lib.isNotEmpty) lib,
      if (route.isNotEmpty) route,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final busy = authState.isLoading;
    final canPop = _canPopRoute(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final splitLayout =
        context.echoWindowClass == EchoWindowClass.expanded && textScale <= 1.3;

    ref.listen<AuthState>(authStateProvider, (previous, next) {
      if (next.errorMessage == null) return;
      final message = next.errorMessage!;
      setState(() => _inlineAuthError = message);
      _showError(message);
      ref.read(authStateProvider.notifier).clearError();
    });

    final spacing = context.echoSpacing;

    return EchoScaffold(
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const IgnorePointer(child: _ConnectStageAtmosphere()),
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: splitLayout ? 1040 : 620),
              child: EchoPageList(
                header: _ConnectTopBar(
                  canPop: canPop,
                  onBack: () => _popRoute(context),
                  onOpenGuide: _showConnectionGuideSheet,
                  onOpenAppearance: _openAppearanceSettings,
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  context.echoPageHorizontalPadding,
                  splitLayout ? spacing.lg : spacing.xs,
                  context.echoPageHorizontalPadding,
                  spacing.xxl,
                ),
                children: splitLayout
                    ? <Widget>[_buildSplitContent(context, authState, busy)]
                    : _buildSingleColumnChildren(context, authState, busy),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSingleColumnChildren(
    BuildContext context,
    AuthState authState,
    bool busy,
  ) {
    final spacing = context.echoSpacing;
    return <Widget>[
      _ConnectHeroHeader(isAddingLibrary: widget.isAddingLibrary),
      SizedBox(height: spacing.sm),
      _buildConnectionForm(context, authState, busy),
    ];
  }

  Widget _buildSplitContent(
    BuildContext context,
    AuthState authState,
    bool busy,
  ) {
    final spacing = context.echoSpacing;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          flex: 5,
          child: Padding(
            padding: EdgeInsets.only(top: spacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _ConnectHeroHeader(
                  isAddingLibrary: widget.isAddingLibrary,
                  expandedStage: true,
                ),
                SizedBox(height: spacing.lg),
                const _CapabilitiesStagePanel(),
              ],
            ),
          ),
        ),
        SizedBox(width: spacing.xl),
        Expanded(
          flex: 6,
          child: _buildConnectionForm(context, authState, busy),
        ),
      ],
    );
  }

  Widget _buildConnectionForm(
    BuildContext context,
    AuthState authState,
    bool busy,
  ) {
    final spacing = context.echoSpacing;
    final colors = context.echoColors;

    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _ConnectGlassCard(
              padding: EdgeInsets.all(spacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildServerEndpointFields(context, busy),
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: spacing.sm),
                    child: const EchoDivider(),
                  ),
                  _buildCredentialsFields(context, busy),
                ],
              ),
            ),
            SizedBox(height: spacing.sm),
            _buildOptionalNamingCard(context, busy),
            if (_inlineAuthError != null) ...<Widget>[
              SizedBox(height: spacing.sm),
              _InlineStatusBanner(
                icon: AppIcons.error,
                accentColor: colors.error,
                title: '连接未成功',
                subtitle: _inlineAuthError!,
              ),
            ],
            if (authState.isLoading) ...<Widget>[
              SizedBox(height: spacing.sm),
              const _LoginBusyStatus(
                label: '正在验证凭据并同步音乐库…',
                icon: AppIcons.signalTower,
              ),
            ],
            SizedBox(height: spacing.sm),
            EchoButton.primary(
              key: const ValueKey<String>('connect-server-submit'),
              label: authState.isLoading ? '正在连接…' : '连接服务器',
              leadingIcon: AppIcons.signalTower,
              enableHaptics: true,
              expand: true,
              onPressed: busy ? null : _login,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServerEndpointFields(BuildContext context, bool busy) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final hasUrl = _serverUrlController.text.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoTextField(
          key: const ValueKey<String>('server-url-field'),
          controller: _serverUrlController,
          focusNode: _serverUrlFocusNode,
          label: '服务器地址',
          hintText: 'https://music.example.com',
          helperText: _serverUrlHelperText(),
          leadingIcon: AppIcons.router,
          enabled: !busy,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          autofillHints: const <String>[AutofillHints.url],
          onSubmitted: (_) => _usernameFocusNode.requestFocus(),
          trailing: hasUrl
              ? EchoIconButton(
                  key: const ValueKey<String>('clear-server-url'),
                  icon: AppIcons.close,
                  label: '清空服务器地址',
                  foregroundColor: colors.muted,
                  onPressed: busy ? null : _clearServerUrl,
                )
              : EchoIconButton(
                  key: const ValueKey<String>('paste-server-url'),
                  icon: AppIcons.paste,
                  label: '粘贴服务器地址',
                  foregroundColor: colors.muted,
                  onPressed: busy ? null : _pasteServerUrl,
                ),
          validator: _validateServerUrl,
        ),
        SizedBox(height: spacing.sm),
        EchoGlassCluster(
          blurBackdrop: false,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _GlassQuickPill(
                key: const ValueKey<String>('quick-scheme-https'),
                label: 'https://',
                semanticLabel: '使用 HTTPS 协议前缀',
                selected: _activeScheme == 'https',
                onPressed: busy ? null : () => _applyScheme('https'),
              ),
              _GlassQuickPill(
                key: const ValueKey<String>('quick-scheme-http'),
                label: 'http://',
                semanticLabel: '使用 HTTP 协议前缀',
                selected: _activeScheme == 'http',
                onPressed: busy ? null : () => _applyScheme('http'),
              ),
              _GlassQuickPill(
                key: const ValueKey<String>('quick-port-4533'),
                label: ':4533',
                semanticLabel: '切换 4533 端口',
                selected: _hasPort4533,
                onPressed: busy ? null : _toggleDefaultPort,
              ),
              _GlassQuickPill(
                key: const ValueKey<String>('probe-server-pill'),
                label: _isDetecting ? '探测中…' : '探测',
                semanticLabel: _isDetecting ? '正在探测服务器能力' : '探测服务器连接与能力',
                leadingIcon: AppIcons.signalTower,
                accented: true,
                onPressed: busy || _isDetecting
                    ? null
                    : () => _probeServer(userInitiated: true),
              ),
            ],
          ),
        ),
        _buildProbeFeedback(context),
      ],
    );
  }

  Widget _buildProbeFeedback(BuildContext context) {
    final spacing = context.echoSpacing;
    final colors = context.echoColors;
    final motion = context.echoMotion;

    Widget child = const SizedBox.shrink();
    if (_isDetecting) {
      child = Padding(
        padding: EdgeInsets.only(top: spacing.sm),
        child: const _LoginBusyStatus(
          label: '正在探测服务器能力…',
          icon: AppIcons.route,
        ),
      );
    } else if (_serverCapabilities case final capabilities?) {
      child = Padding(
        padding: EdgeInsets.only(top: spacing.sm),
        child: _ServerCapabilitiesBanner(
          capabilities: capabilities,
          serverUrl: _normalizedServerUrl,
        ),
      );
    } else if (_probeError != null) {
      child = Padding(
        padding: EdgeInsets.only(top: spacing.sm),
        child: _InlineStatusBanner(
          icon: AppIcons.warning,
          accentColor: colors.warning,
          title: '未能连通该地址',
          subtitle: _probeError!,
        ),
      );
    }

    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: motion.resolve(context, motion.state),
      curve: motion.easeOut,
      child: child,
    );
  }

  Widget _buildCredentialsFields(BuildContext context, bool busy) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final isApiKey = _authMode == _LoginAuthMode.apiKey;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoSegments(
          key: const ValueKey<String>('login-auth-mode-segments'),
          labels: const <String>['密码认证', 'API Key'],
          semanticLabels: const <String>['认证方式，密码认证', '认证方式，API Key'],
          selected: isApiKey ? 1 : 0,
          onSelected: (index) {
            if (busy) return;
            final next = index == 1
                ? _LoginAuthMode.apiKey
                : _LoginAuthMode.password;
            if (next == _authMode) return;
            EchoHaptics.play(context, EchoHaptic.selection);
            setState(() {
              _authMode = next;
              _inlineAuthError = null;
            });
          },
        ),
        SizedBox(height: spacing.sm),
        EchoTextField(
          key: const ValueKey<String>('login-username-field'),
          controller: _usernameController,
          focusNode: _usernameFocusNode,
          label: '用户名',
          hintText: '输入账户用户名',
          leadingIcon: AppIcons.profile,
          enabled: !busy,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          autofillHints: const <String>[AutofillHints.username],
          onSubmitted: (_) {
            if (isApiKey) {
              _apiKeyFocusNode.requestFocus();
            } else {
              _passwordFocusNode.requestFocus();
            }
          },
          validator: (value) {
            if (value == null || value.trim().isEmpty) return '请输入用户名';
            return null;
          },
        ),
        SizedBox(height: spacing.sm),
        EchoPanelSwitcher(
          showSecond: isApiKey,
          keepFirstAlive: true,
          first: EchoTextField(
            key: const ValueKey<String>('login-password-field'),
            controller: _passwordController,
            focusNode: _passwordFocusNode,
            label: '密码',
            hintText: '输入账户密码',
            leadingIcon: AppIcons.shield,
            enabled: !busy,
            obscureText: !_showPassword,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            autofillHints: const <String>[AutofillHints.password],
            onSubmitted: (_) => _login(),
            trailing: EchoIconButton(
              key: const ValueKey<String>('toggle-password-visibility'),
              icon: _showPassword ? AppIcons.eyeOff : AppIcons.eye,
              label: _showPassword ? '隐藏密码' : '显示密码',
              foregroundColor: colors.muted,
              onPressed: busy
                  ? null
                  : () => setState(() => _showPassword = !_showPassword),
            ),
            validator: (value) {
              if (_authMode != _LoginAuthMode.password) return null;
              if (value == null || value.isEmpty) return '请输入密码';
              return null;
            },
          ),
          second: EchoTextField(
            key: const ValueKey<String>('login-api-key-field'),
            controller: _apiKeyController,
            focusNode: _apiKeyFocusNode,
            label: 'API Key',
            hintText: '粘贴 OpenSubsonic API Key',
            leadingIcon: AppIcons.key,
            enabled: !busy,
            obscureText: !_showApiKey,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _login(),
            trailing: EchoIconButton(
              key: const ValueKey<String>('toggle-api-key-visibility'),
              icon: _showApiKey ? AppIcons.eyeOff : AppIcons.eye,
              label: _showApiKey ? '隐藏 API Key' : '显示 API Key',
              foregroundColor: colors.muted,
              onPressed: busy
                  ? null
                  : () => setState(() => _showApiKey = !_showApiKey),
            ),
            validator: (value) {
              if (_authMode != _LoginAuthMode.apiKey) return null;
              if (value == null || value.trim().isEmpty) return '请输入 API Key';
              return null;
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOptionalNamingCard(BuildContext context, bool busy) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final motion = context.echoMotion;
    final summary = _optionalSummaryText();

    return _ConnectGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          EchoPressable(
            key: const ValueKey<String>('toggle-optional-naming'),
            toggled: _showOptionalFields,
            enableHaptics: true,
            haptic: EchoHaptic.selection,
            semanticLabel:
                '自定义名称与线路，$summary，${_showOptionalFields ? '已展开' : '已收起'}',
            borderRadius: _showOptionalFields
                ? BorderRadius.vertical(top: context.echoRadii.scene.topLeft)
                : context.echoRadii.scene,
            onPressed: busy
                ? null
                : () => setState(
                    () => _showOptionalFields = !_showOptionalFields,
                  ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: spacing.md,
                vertical: spacing.xs,
              ),
              child: Row(
                children: <Widget>[
                  Icon(AppIcons.library, size: 20, color: colors.muted),
                  SizedBox(width: spacing.sm),
                  Expanded(
                    child: Text(
                      '自定义名称与线路',
                      style: context.echoTypography.title,
                    ),
                  ),
                  if (MediaQuery.textScalerOf(context).scale(1) <=
                      1.25) ...<Widget>[
                    SizedBox(width: spacing.xs),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 116),
                      child: Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: context.echoTypography.metadata.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ],
                  SizedBox(width: spacing.xs),
                  AnimatedRotation(
                    turns: _showOptionalFields ? 0.5 : 0,
                    duration: motion.resolve(context, motion.state),
                    curve: motion.easeOut,
                    child: Icon(
                      AppIcons.chevronDown,
                      size: 20,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            alignment: Alignment.topCenter,
            duration: motion.resolve(context, motion.state),
            curve: motion.easeOut,
            child: !_showOptionalFields
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const EchoDivider(),
                      Padding(
                        padding: EdgeInsets.all(spacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            EchoTextField(
                              key: const ValueKey<String>('library-name-field'),
                              controller: _libraryNameController,
                              label: '音乐库名称（可选）',
                              hintText: '例如：家庭 NAS',
                              helperText: '不填写则自动使用服务器类型。',
                              leadingIcon: AppIcons.library,
                              enabled: !busy,
                              textInputAction: TextInputAction.next,
                            ),
                            SizedBox(height: spacing.md),
                            EchoTextField(
                              key: const ValueKey<String>(
                                'address-label-field',
                              ),
                              controller: _addressLabelController,
                              label: '线路名称（可选）',
                              hintText: '例如：主线路 / 家里',
                              helperText: '不填写则默认使用 Primary。',
                              leadingIcon: AppIcons.route,
                              enabled: !busy,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _login(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Calm ambient light field behind the first screen so Liquid Glass controls
/// refract soft studio depth without continuous GPU animation.
class _ConnectStageAtmosphere extends StatelessWidget {
  const _ConnectStageAtmosphere();

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.highContrastOf(context)) {
      return const SizedBox.expand();
    }
    final colors = context.echoColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final oled = colors.canvas == Colors.black;
    return RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey<String>('connect-stage-atmosphere'),
        painter: _ConnectAtmospherePainter(
          accent: colors.accent,
          tint: colors.contentTint,
          dark: dark,
          oled: oled,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ConnectAtmospherePainter extends CustomPainter {
  const _ConnectAtmospherePainter({
    required this.accent,
    required this.tint,
    required this.dark,
    required this.oled,
  });

  final Color accent;
  final Color tint;
  final bool dark;
  final bool oled;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final reachBase = math.max(size.width, size.height * 0.82);
    final paint = Paint();

    void drawPool(
      double x,
      double y,
      double reach,
      Color hue,
      double peakAlpha,
    ) {
      final center = Offset(size.width * x, size.height * y);
      final radius = reachBase * reach;
      final bounds = Rect.fromCircle(center: center, radius: radius);
      paint.shader = RadialGradient(
        colors: <Color>[
          hue.withValues(alpha: peakAlpha),
          hue.withValues(alpha: peakAlpha * 0.46),
          hue.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.52, 1],
      ).createShader(bounds);
      canvas.drawRect(bounds.intersect(area), paint);
    }

    final scale = oled ? 0.72 : 1.0;
    drawPool(0.14, 0.10, 0.62, accent, (dark ? 0.28 : 0.19) * scale);
    drawPool(0.88, 0.36, 0.58, tint, (dark ? 0.34 : 0.17) * scale);
    drawPool(
      0.22,
      0.76,
      0.52,
      Color.lerp(accent, tint, 0.45)!,
      (dark ? 0.18 : 0.12) * scale,
    );
  }

  @override
  bool shouldRepaint(_ConnectAtmospherePainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.tint != tint ||
      oldDelegate.dark != dark ||
      oldDelegate.oled != oled;
}

/// Translucent Liquid Glass panel for first-screen form groups, falling back
/// cleanly to an opaque [EchoSurface] in high-contrast or reduced-motion mode.
class _ConnectGlassCard extends StatelessWidget {
  const _ConnectGlassCard({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final content = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    if (EchoGlass.qualityOf(context) == null) {
      return EchoSurface(
        borderRadius: context.echoRadii.scene,
        borderColor: colors.surface == colors.canvas ? colors.divider : null,
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }
    final glassBase = colors.surface == Colors.black
        ? EchoColors.nightSurface
        : colors.surface;
    return EchoGlassSurface(
      color: glassBase,
      kind: EchoGlassKind.sheet,
      radius: context.echoRadii.scene.topLeft.x,
      clip: true,
      child: content,
    );
  }
}

class _ConnectTopBar extends StatelessWidget {
  const _ConnectTopBar({
    required this.canPop,
    required this.onBack,
    required this.onOpenGuide,
    required this.onOpenAppearance,
  });

  final bool canPop;
  final VoidCallback onBack;
  final VoidCallback onOpenGuide;
  final VoidCallback onOpenAppearance;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final colors = context.echoColors;

    return SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            canPop ? spacing.sm : spacing.md,
            spacing.xs,
            spacing.sm,
            spacing.xs,
          ),
          child: EchoGlassCluster(
            child: Row(
              children: <Widget>[
                if (canPop)
                  EchoHeaderActions(
                    actions: <Widget>[
                      EchoIconButton(
                        icon: AppIcons.back,
                        label: '返回',
                        iconSize: 26,
                        onPressed: onBack,
                      ),
                    ],
                  )
                else
                  EchoGlassSurface(
                    color: colors.surface,
                    radius: 20,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: spacing.sm,
                        vertical: spacing.xs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            AppIcons.musicFilled,
                            size: 16,
                            color: colors.accent,
                          ),
                          SizedBox(width: spacing.xs),
                          Text(
                            'Echoes',
                            style: context.echoTypography.label.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const Spacer(),
                EchoHeaderActions(
                  actions: <Widget>[
                    EchoIconButton(
                      icon: AppIcons.help,
                      label: '连接说明',
                      onPressed: onOpenGuide,
                    ),
                    EchoIconButton(
                      icon: AppIcons.appearance,
                      label: '外观与触觉',
                      onPressed: onOpenAppearance,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectHeroHeader extends StatelessWidget {
  const _ConnectHeroHeader({
    required this.isAddingLibrary,
    this.expandedStage = false,
  });

  final bool isAddingLibrary;
  final bool expandedStage;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final emblemSize = expandedStage ? 64.0 : 48.0;
    final emblemRadius = expandedStage ? 20.0 : 15.0;
    final emblemBase = Color.alphaBlend(
      colors.accent.withValues(alpha: dark ? 0.22 : 0.12),
      colors.surface,
    );

    final badge = ExcludeSemantics(
      child: SizedBox.square(
        dimension: emblemSize,
        child: EchoGlassSurface(
          color: emblemBase,
          radius: emblemRadius,
          child: Center(
            child: Icon(
              AppIcons.signalTower,
              size: expandedStage ? 30 : 24,
              color: colors.accent,
            ),
          ),
        ),
      ),
    );

    final subtitle = isAddingLibrary
        ? '连接另一台自托管音乐服务器或独立账户。'
        : expandedStage
        ? '接入 Navidrome、Subsonic 或 OpenSubsonic 音乐库，随时随地回响。'
        : '支持 Navidrome、Subsonic 与 OpenSubsonic';

    if (expandedStage) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          badge,
          SizedBox(height: spacing.md),
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(
              '连接到服务器',
              style: context.echoTypography.headline.copyWith(fontSize: 26),
            ),
          ),
          SizedBox(height: spacing.xs),
          Text(
            subtitle,
            style: context.echoTypography.body.copyWith(color: colors.muted),
          ),
        ],
      );
    }

    final narrow =
        MediaQuery.sizeOf(context).width < 340 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.35;

    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          badge,
          SizedBox(height: spacing.sm),
          Semantics(
            header: true,
            namesRoute: true,
            child: Text('连接到服务器', style: context.echoTypography.display),
          ),
          SizedBox(height: spacing.xxs),
          Text(
            subtitle,
            style: context.echoTypography.body.copyWith(color: colors.muted),
          ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        badge,
        SizedBox(width: spacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(
                header: true,
                namesRoute: true,
                child: Text('连接到服务器', style: context.echoTypography.display),
              ),
              SizedBox(height: spacing.xxs),
              Text(
                subtitle,
                style: context.echoTypography.metadata.copyWith(
                  color: colors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GlassQuickPill extends StatelessWidget {
  const _GlassQuickPill({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.leadingIcon,
    this.selected = false,
    this.accented = false,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;
  final bool selected;
  final bool accented;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onPressed != null;
    final solid = EchoGlass.qualityOf(context) == null;

    final baseColor = selected
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: dark ? 0.26 : 0.14),
            colors.surface,
          )
        : accented
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: dark ? 0.14 : 0.08),
            colors.raised,
          )
        : colors.raised;

    final foreground = !enabled
        ? colors.onDisabled
        : selected || accented
        ? colors.ink
        : colors.muted;
    final glyphColor = !enabled
        ? colors.onDisabled
        : selected || accented
        ? colors.accent
        : colors.muted;

    final face = Padding(
      padding: EdgeInsets.symmetric(horizontal: spacing.xs + 2, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (selected) ...<Widget>[
            Icon(AppIcons.check, size: 15, color: glyphColor),
            SizedBox(width: spacing.xxs),
          ] else if (leadingIcon != null) ...<Widget>[
            Icon(leadingIcon, size: 15, color: glyphColor),
            SizedBox(width: spacing.xxs),
          ],
          Flexible(
            child: Text(
              label,
              style: context.echoTypography.label.copyWith(
                color: foreground,
                fontWeight: selected || accented
                    ? FontWeight.w700
                    : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    final pressable = EchoPressable(
      semanticLabel: semanticLabel,
      selected: selected ? true : null,
      onPressed: onPressed,
      minimumSize: const Size(48, 34),
      borderRadius: context.echoRadii.pill,
      scaleOnPress: solid,
      decoration: solid
          ? BoxDecoration(
              color: baseColor,
              border: selected || MediaQuery.highContrastOf(context)
                  ? Border.all(
                      color: selected ? colors.accent : colors.controlBoundary,
                    )
                  : null,
            )
          : null,
      child: face,
    );

    if (solid) return pressable;
    return EchoGlassSurface(
      color: baseColor,
      radius: 20,
      interactive: enabled,
      child: pressable,
    );
  }
}

class _ServerCapabilitiesBanner extends StatelessWidget {
  const _ServerCapabilitiesBanner({
    required this.capabilities,
    required this.serverUrl,
  });

  final ServerCapabilities capabilities;
  final String serverUrl;

  String _formatServerName(String? rawType) {
    final trimmed = rawType?.trim() ?? '';
    if (trimmed.isEmpty) return 'Subsonic 兼容服务';
    final lower = trimmed.toLowerCase();
    return switch (lower) {
      'navidrome' => 'Navidrome',
      'subsonic' => 'Subsonic',
      'gonic' => 'Gonic',
      'airsonic' || 'airsonic-advanced' => 'Airsonic',
      'ampache' => 'Ampache',
      _ => trimmed[0].toUpperCase() + trimmed.substring(1),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final serverName = _formatServerName(capabilities.serverType);
    final version = capabilities.serverVersion?.trim();
    final heading = version == null || version.isEmpty
        ? '已连通 · $serverName'
        : '已连通 · $serverName $version';
    final scope = serverRouteScope(serverUrl);
    final details = <String>[
      capabilities.isOpenSubsonic
          ? 'OpenSubsonic · 支持 API Key'
          : 'Subsonic API',
      if (scope != '网络类型未知') scope,
      if (capabilities.latencyMs != null) '${capabilities.latencyMs} ms',
    ].join(' · ');

    return _InlineStatusBanner(
      icon: AppIcons.checkCircle,
      accentColor: colors.accent,
      title: heading,
      subtitle: details,
    );
  }
}

class _InlineStatusBanner extends StatelessWidget {
  const _InlineStatusBanner({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = Color.alphaBlend(
      accentColor.withValues(alpha: dark ? 0.14 : 0.08),
      colors.raised,
    );

    return Semantics(
      container: true,
      liveRegion: true,
      label: '$title，$subtitle',
      child: ExcludeSemantics(
        child: EchoSurface(
          level: EchoSurfaceLevel.raised,
          color: fill,
          borderColor: accentColor.withValues(alpha: dark ? 0.42 : 0.32),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.sm,
            vertical: spacing.xs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 20, color: accentColor),
              SizedBox(width: spacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(title, style: context.echoTypography.label),
                    SizedBox(height: spacing.xxs / 2),
                    Text(
                      subtitle,
                      style: context.echoTypography.metadata.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CapabilitiesStagePanel extends StatelessWidget {
  const _CapabilitiesStagePanel();

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;

    return _ConnectGlassCard(
      padding: EdgeInsets.all(spacing.md),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _GuideItem(
            icon: AppIcons.router,
            title: '自建曲库直连',
            description: '原生兼容 Navidrome、Subsonic 与 OpenSubsonic 扩展能力。',
          ),
          _GuideItem(
            icon: AppIcons.shield,
            title: '安全摘要与免密令牌',
            description: '支持密码 Token + Salt 校验，或直接使用 OpenSubsonic API Key。',
          ),
          _GuideItem(
            icon: AppIcons.route,
            title: '多线路无感切换',
            description: '连接后可配置家庭局域网与公网反代多条线路，自动测速回退。',
            isLast: true,
          ),
        ],
      ),
    );
  }
}

class _GuideItem extends StatelessWidget {
  const _GuideItem({
    required this.icon,
    required this.title,
    required this.description,
    this.isLast = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : spacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: dark ? 0.18 : 0.10),
              borderRadius: context.echoRadii.control,
            ),
            child: SizedBox.square(
              dimension: 40,
              child: Center(child: Icon(icon, size: 20, color: colors.accent)),
            ),
          ),
          SizedBox(width: spacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title, style: context.echoTypography.title),
                SizedBox(height: spacing.xxs),
                Text(
                  description,
                  style: context.echoTypography.body.copyWith(
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginBusyStatus extends StatelessWidget {
  const _LoginBusyStatus({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: context.echoColors.accent),
            SizedBox(width: spacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(label, style: context.echoTypography.metadata),
                  SizedBox(height: spacing.xxs),
                  const EchoSkeleton.line(height: 4),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
