import 'dart:typed_data';

import 'package:flutter/material.dart';

class SnapshotViewer extends StatelessWidget {
  const SnapshotViewer({
    super.key,
    required this.bytes,
    required this.fps,
    required this.cameraConnected,
    required this.isWatching,
  });

  final Uint8List? bytes;
  final double fps;
  final bool cameraConnected;
  final bool isWatching;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: bytes == null
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isWatching ? Icons.videocam_off_outlined : Icons.videocam_outlined,
                      size: 48,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isWatching ? 'Waiting for camera snapshot...' : 'No live snapshot yet',
                      style: tt.titleMedium?.copyWith(color: cs.onSurface),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isWatching
                          ? 'Make sure the Orange Pi camera & laptop server are running.'
                          : 'Press Start Watching to connect automatically over Wi-Fi.',
                      style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : InkWell(
              onTap: () => _openZoomSheet(context, bytes!),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: cs.surfaceContainerLowest,
                    child: Image.memory(
                      bytes!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      semanticLabel: 'Latest camera snapshot from child device',
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: cs.surface.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            cameraConnected ? Icons.circle : Icons.pause_circle_outline,
                            size: 10,
                            color: cameraConnected ? Colors.greenAccent : cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            cameraConnected ? '${fps.toStringAsFixed(1)} FPS' : 'STALE',
                            style: tt.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: cs.surface.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.zoom_in_rounded, size: 16, color: cs.onSurface),
                          const SizedBox(width: 4),
                          Text('Tap to zoom', style: tt.labelSmall),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  void _openZoomSheet(BuildContext context, Uint8List imageBytes) {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cs.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Camera Snapshot',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Close snapshot',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: InteractiveViewer(
                  maxScale: 4.0,
                  child: Center(child: Image.memory(imageBytes, fit: BoxFit.contain)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

