import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../providers/home_pins_provider.dart';
import '../../../widgets/echo_artwork.dart';
import '../../library/pages/album_detail_page.dart';
import '../../library/pages/artist_detail_page.dart';
import '../../library/pages/playlist_detail_page.dart';
import '../../library/pages/starred_page.dart';

export '../../../providers/home_pins_provider.dart' show HomePin;

Future<void> _toggle(WidgetRef ref, HomePin pin, bool pinned) async {
  final notifier = ref.read(currentHomePinsProvider.notifier);
  final items = ref.read(currentHomePinsProvider);
  if (!pinned && items.length >= HomePinsNotifier.limit) {
    ToastNotifier.show('首页最多固定 6 项，可在「我的常用」中管理');
    return;
  }
  final saved = await notifier.setPinned(pin, !pinned);
  ToastNotifier.show(
    !saved
        ? '未能保存首页快捷方式'
        : pinned
        ? '已取消固定'
        : '已固定到首页',
  );
}

class HomePinAction extends ConsumerWidget {
  const HomePinAction({super.key, required this.pin});
  final HomePin pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinned = ref.watch(currentHomePinsProvider).any(pin.matches);
    return EchoActionRow(
      icon: pinned ? AppIcons.homeFilled : AppIcons.home,
      title: pinned ? '取消首页固定' : '固定到首页',
      onPressed: ref.watch(homeLibraryIdProvider).isEmpty
          ? null
          : () {
              _toggle(ref, pin, pinned);
              Navigator.pop(context);
            },
    );
  }
}

class HomePinButton extends ConsumerWidget {
  const HomePinButton({super.key, required this.pin});
  final HomePin pin;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinned = ref.watch(currentHomePinsProvider).any(pin.matches);
    return EchoIconButton(
      icon: pinned ? AppIcons.homeFilled : AppIcons.home,
      selected: pinned,
      label: pinned ? '取消首页固定：${pin.name}' : '固定到首页：${pin.name}',
      onPressed: ref.watch(homeLibraryIdProvider).isEmpty
          ? null
          : () => _toggle(ref, pin, pinned),
    );
  }
}

class HomePinsSection extends StatelessWidget {
  const HomePinsSection({super.key, required this.pins});
  final List<HomePin> pins;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final size = MediaQuery.textScalerOf(
      context,
    ).scale(96).clamp(96.0, 160.0).toDouble();
    return Padding(
      padding: EdgeInsets.only(bottom: spacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EchoSectionHeader(
            title: '我的常用',
            actionLabel: '管理',
            onAction: () => _manage(context),
          ),
          SizedBox(height: spacing.xs),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final pin in pins) ...[
                  if (pin != pins.first) SizedBox(width: spacing.sm),
                  EchoPressable(
                    semanticLabel: '${pin.type.label}，${pin.name}',
                    onPressed: () => _open(context, pin),
                    onLongPress: () => _manage(context),
                    child: SizedBox(
                      width: size,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: spacing.xxs),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (pin.type == HomePinType.favorites)
                              SizedBox.square(
                                dimension: size,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: context.echoColors.raised,
                                    borderRadius: context.echoRadii.control,
                                  ),
                                  child: Icon(
                                    AppIcons.heart,
                                    size: size * .38,
                                    color: context.echoColors.accent,
                                  ),
                                ),
                              )
                            else
                              EchoArtwork(
                                coverArtId: pin.coverArt,
                                semanticLabel: pin.name,
                                size: size,
                                requestSize: pin.type == HomePinType.playlist
                                    ? playlistArtworkRequestSize
                                    : null,
                                borderRadius: context.echoRadii.control,
                                shape: pin.type == HomePinType.artist
                                    ? EchoArtworkShape.circle
                                    : EchoArtworkShape.rounded,
                              ),
                            SizedBox(height: spacing.xs),
                            Text(
                              pin.name,
                              style: context.echoTypography.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              pin.type.label,
                              style: context.echoTypography.metadata.copyWith(
                                color: context.echoColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, HomePin pin) {
    Navigator.of(context).push<void>(
      EchoPageRoute<void>(
        context: context,
        builder: (_) => switch (pin.type) {
          HomePinType.album => AlbumDetailPage(albumId: pin.id),
          HomePinType.playlist => PlaylistDetailPage(playlistId: pin.id),
          HomePinType.artist => ArtistDetailPage(artistId: pin.id),
          HomePinType.favorites => StarredPage(
            initialTab:
                StarredTab.values.asNameMap()[pin.id] ?? StarredTab.songs,
          ),
        },
      ),
    );
  }

  void _manage(BuildContext context) {
    showEchoBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final items = ref.watch(currentHomePinsProvider);
          return EchoBottomSheet(
            title: '管理常用',
            subtitle: '在专辑、歌手、歌单或收藏夹中固定到首页。',
            constrainToAvailableHeight: true,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in items)
                    EchoActionRow(
                      icon: AppIcons.removeCircle,
                      title: item.name,
                      subtitle: item.type.label,
                      semanticLabel: '取消首页固定：${item.name}',
                      onPressed: () => _toggle(ref, item, true),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
