part of 'song_metadata_edit_page.dart';

class _ChangesSheet extends StatelessWidget {
  const _ChangesSheet({required this.draft, required this.onRestore});

  final _MetadataDraft draft;
  final ValueChanged<_MetadataFieldKey> onRestore;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final changes = draft.changes;
    return EchoBottomSheet(
      title: '本次修改',
      constrainToAvailableHeight: true,
      child: SingleChildScrollView(
        child: Column(
          children: [
            for (final key in changes) ...[
              if (key != changes.first) const EchoDivider(),
              Padding(
                padding: EdgeInsets.symmetric(vertical: spacing.sm),
                child: Row(
                  children: [
                    Expanded(child: _diff(context, key)),
                    EchoIconButton(
                      label: '恢复${_metadataFieldLabel(key)}',
                      icon: AppIcons.restorePlayback,
                      onPressed: () => onRestore(key),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _diff(BuildContext context, _MetadataFieldKey key) {
    final typography = context.echoTypography;
    final previous = draft.original(key);
    final value = draft.value(key);
    final cover = key == _MetadataFieldKey.coverUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          cover ? '封面' : _metadataFieldLabel(key),
          style: typography.metadata,
        ),
        SizedBox(height: context.echoSpacing.xxs),
        if (cover)
          _NetworkCoverArt(url: value, size: 72, semanticLabel: '新封面')
        else ...[
          if (previous.isNotEmpty)
            Text(
              previous,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: typography.metadata.copyWith(
                decoration: TextDecoration.lineThrough,
              ),
            ),
          Text(
            value.isEmpty ? '将清空' : value,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: typography.body.copyWith(
              color: value.isEmpty
                  ? context.echoColors.error
                  : context.echoColors.accent,
            ),
          ),
        ],
      ],
    );
  }
}

class _SongArtwork extends StatelessWidget {
  const _SongArtwork({
    required this.artwork,
    required this.url,
    required this.size,
  });

  final String? artwork;
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (url.isNotEmpty) {
      return _NetworkCoverArt(
        url: url,
        size: size,
        semanticLabel: '新封面',
        showMessage: size >= 144,
      );
    }
    return ClipRRect(
      borderRadius: context.echoRadii.surface,
      child: CoverArtImage(
        coverArtId: artwork,
        semanticLabel: '音乐库封面',
        size: size,
      ),
    );
  }
}

class _CoverSheet extends StatefulWidget {
  const _CoverSheet({required this.artwork, required this.url});

  final String? artwork;
  final String url;

  @override
  State<_CoverSheet> createState() => _CoverSheetState();
}

class _CoverSheetState extends State<_CoverSheet> {
  late final _url = TextEditingController(text: widget.url);
  late String _preview = widget.url;
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  void _previewUrl() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _preview = _url.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: EchoBottomSheet(
        title: '更换封面',
        constrainToAvailableHeight: true,
        compactHeader: true,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: _SongArtwork(
                    artwork: widget.artwork,
                    url: _preview,
                    size: 164,
                  ),
                ),
                SizedBox(height: spacing.md),
                EchoTextField(
                  controller: _url,
                  label: '封面 URL',
                  hintText: '粘贴图片地址',
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _previewUrl(),
                  validator: (value) {
                    final url = value?.trim() ?? '';
                    return url.isEmpty || _isHttpUrl(url)
                        ? null
                        : '请输入有效的 HTTP 或 HTTPS 地址';
                  },
                ),
                SizedBox(height: spacing.md),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _url,
                  builder: (_, input, _) {
                    final url = input.text.trim();
                    final preview = url.isNotEmpty && _preview != url;
                    return _AdaptiveSheetActions(
                      secondaryLabel: widget.url.isEmpty ? '取消' : '恢复原封面',
                      onSecondary: () => Navigator.pop(
                        context,
                        widget.url.isEmpty ? null : '',
                      ),
                      primaryLabel: preview ? '预览封面' : '使用此封面',
                      onPrimary: preview
                          ? _previewUrl
                          : url.isEmpty || url == widget.url
                          ? null
                          : () => Navigator.pop(context, url),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NetworkCoverArt extends StatelessWidget {
  const _NetworkCoverArt({
    required this.url,
    required this.size,
    required this.semanticLabel,
    this.showMessage = false,
  });

  final String url;
  final double size;
  final String semanticLabel;
  final bool showMessage;

  @override
  Widget build(BuildContext context) {
    final normalizedUrl = url.trim();
    Widget child;
    if (normalizedUrl.isEmpty) {
      child = _CoverFallback(
        icon: AppIcons.image,
        message: showMessage ? '暂无封面' : null,
      );
    } else if (!_isHttpUrl(normalizedUrl)) {
      child = _CoverFallback(
        icon: AppIcons.image,
        message: showMessage ? '请输入有效的 HTTP 或 HTTPS 地址' : null,
      );
    } else {
      child = Image.network(
        normalizedUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        frameBuilder: (context, image, frame, synchronous) => EchoContentReveal(
          loading: frame == null && !synchronous,
          skeleton: EchoSkeleton(
            width: size,
            height: size,
            borderRadius: context.echoRadii.surface,
          ),
          child: image,
        ),
        errorBuilder: (context, error, stackTrace) => _CoverFallback(
          icon: AppIcons.brokenImage,
          message: showMessage ? '无法加载封面' : null,
        ),
      );
    }

    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: context.echoRadii.surface,
          child: SizedBox.square(dimension: size, child: child),
        ),
      ),
    );
  }
}

bool _isHttpUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.icon, this.message});

  final IconData icon;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return EchoSurface(
      level: EchoSurfaceLevel.raised,
      borderRadius: BorderRadius.zero,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 28, color: context.echoColors.muted),
            if (message != null) ...<Widget>[
              SizedBox(height: context.echoSpacing.xs),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.echoSpacing.xs,
                ),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: context.echoTypography.metadata.copyWith(
                    color: context.echoColors.muted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AdaptiveSheetActions extends StatelessWidget {
  const _AdaptiveSheetActions({
    required this.secondaryLabel,
    required this.onSecondary,
    required this.primaryLabel,
    required this.onPrimary,
    this.primaryIcon,
    this.primaryDestructive = false,
  });

  final String secondaryLabel;
  final VoidCallback onSecondary;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final IconData? primaryIcon;
  final bool primaryDestructive;

  @override
  Widget build(BuildContext context) {
    final secondary = EchoButton.secondary(
      label: secondaryLabel,
      expand: true,
      onPressed: onSecondary,
    );
    final primary = primaryDestructive
        ? EchoButton.destructive(
            label: primaryLabel,
            leadingIcon: primaryIcon,
            expand: true,
            onPressed: onPrimary,
          )
        : EchoButton.primary(
            label: primaryLabel,
            leadingIcon: primaryIcon,
            expand: true,
            onPressed: onPrimary,
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final stack = constraints.maxWidth < 420 || textScale > 1.3;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              secondary,
              SizedBox(height: context.echoSpacing.sm),
              primary,
            ],
          );
        }
        return Row(
          children: <Widget>[
            Expanded(child: secondary),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(child: primary),
          ],
        );
      },
    );
  }
}
