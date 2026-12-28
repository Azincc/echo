import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/audio_quality.dart';
import '../../../providers/player_provider.dart';

/// An original stream can be lossy. Describe the actual file or stream, never
/// promote an encoder setting or a missing bit rate to a lossless claim.
class PlayerQualityBadge extends ConsumerStatefulWidget {
  const PlayerQualityBadge({super.key});

  @override
  ConsumerState<PlayerQualityBadge> createState() => _PlayerQualityBadgeState();
}

class _PlayerQualityBadgeState extends ConsumerState<PlayerQualityBadge> {
  bool _details = false;

  static String _formatRate(int rate) {
    final digits = rate % 1000 == 0
        ? 0
        : rate % 100 == 0
        ? 1
        : 2;
    return '${(rate / 1000).toStringAsFixed(digits)}kHz';
  }

  static String? _codec(String? suffix, String? type) {
    final extension = suffix?.trim().replaceFirst(RegExp(r'^\.'), '');
    final mime = type?.split(';').first.trim().toLowerCase() ?? '';
    final format = extension?.isNotEmpty == true
        ? extension!
        : mime.startsWith('audio/')
        ? mime.substring(6)
        : '';
    return switch (format.toLowerCase().replaceFirst(RegExp('^x-'), '')) {
      'mpeg' || 'mp3' => 'MP3',
      'flac' => 'FLAC',
      'alac' => 'ALAC',
      'wav' || 'wave' => 'WAV',
      'aif' || 'aiff' => 'AIFF',
      'aac' => 'AAC',
      'm4a' || 'mp4' => 'M4A',
      'opus' => 'Opus',
      'ogg' || 'vorbis' => 'Ogg',
      'dsf' || 'dff' => 'DSD',
      'ape' => 'APE',
      'wma' => 'WMA',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(
      playerProvider.select(
        (s) => (
          suffix: s.currentSong?.suffix,
          type: s.currentSong?.contentType,
          rate: s.currentSong?.samplingRate ?? 0,
          depth: s.currentSong?.bitDepth ?? 0,
          bitrate: s.currentBitRateKbps,
          fileRate: s.currentSong?.bitRate ?? 0,
          source: s.playbackSource,
          original:
              s.currentQuality == null ||
              s.currentQuality == AudioQualityLevel.original,
          preview: s.currentSong?.isPreview == true,
          label: s.currentSong?.previewQualityLabel?.trim() ?? '',
        ),
      ),
    );
    final rate = data.bitrate > 0
        ? data.bitrate
        : !data.original
        ? 0
        : data.fileRate >= 10000
        ? data.fileRate ~/ 1000
        : data.fileRate;
    final bitrate = rate > 0 ? '$rate kbps' : '';
    final parts = <String>[];
    if (data.preview &&
        data.label.isNotEmpty &&
        !RegExp(
          r'未知|unknown|^n/a$',
          caseSensitive: false,
        ).hasMatch(data.label)) {
      parts.add(data.label);
    } else if (data.original) {
      final codec = _codec(data.suffix, data.type);
      if (codec != null) parts.add(codec);
      final spec = [
        if (data.depth > 0) '${data.depth}bit',
        if (data.rate > 0) _formatRate(data.rate),
      ].join(' / ');
      if (spec.isNotEmpty) parts.add(spec);
    }
    if (parts.isEmpty && bitrate.isNotEmpty) parts.add(bitrate);
    if (parts.isEmpty) return const SizedBox.shrink();

    final format = parts.join(' · ');
    final source = switch (data.source) {
      PlaybackSource.downloaded => '本地已下载',
      PlaybackSource.cached => '本地缓存',
      PlaybackSource.stream => '流媒体',
      null => '',
    };
    final detail = [
      if (source.isNotEmpty) source,
      if (bitrate.isNotEmpty) bitrate else format,
    ].join(' · ');
    final label = _details ? detail : format;
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        color: context.echoColors.ink.withValues(alpha: .075),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: context.echoTypography.metadata.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: context.echoColors.ink,
            ),
          ),
        ),
      ),
    );
    const key = ValueKey('full_player_quality_metadata');
    if (detail == format) return Center(key: key, child: badge);
    return EchoPressable(
      key: key,
      semanticLabel: '$label，${_details ? '显示音频格式' : '显示播放详情'}',
      onPressed: () => setState(() => _details = !_details),
      feedbackAlignment: Alignment.center,
      borderRadius: BorderRadius.circular(6),
      child: badge,
    );
  }
}
