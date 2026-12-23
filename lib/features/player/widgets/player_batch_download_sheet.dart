import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/data/download_gateway.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/features/player/widgets/episode_list.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';
import 'package:grain_video/core/constants/route_queries.dart';

Future<void> showPlayerBatchDownloadSheet(BuildContext context) {
  final container = ProviderScope.containerOf(context);
  final state = container.read(playerControllerProvider);
  return showPlayerSheet(
    context,
    title: FlutterI18n.translate(context, 'player.batchDownloadTitle'),
    child: _BatchDownloadBody(
      episodes: state.episodes,
      paramsOf: (e) => {
        RouteQueryKeys.pkg: state.args.src,
        RouteQueryKeys.bangumi: state.args.bangumi,
        RouteQueryKeys.ep: e.url,
        RouteQueryKeys.title: state.args.title,
        RouteQueryKeys.cover: state.cover,
        RouteQueryKeys.eptitle: e.title,
      },
    ),
  );
}

class _BatchDownloadBody extends StatefulWidget {
  const _BatchDownloadBody({required this.episodes, required this.paramsOf});

  final List<Episode> episodes;
  final Map<String, String> Function(Episode episode) paramsOf;

  @override
  State<_BatchDownloadBody> createState() => _BatchDownloadBodyState();
}

class _BatchDownloadBodyState extends State<_BatchDownloadBody> {
  final Set<int> _selected = {};
  var _busy = false;

  bool _enqueued(int i) =>
      DownloadGateway.isEnqueued?.call(
        widget.paramsOf(widget.episodes[i])[RouteQueryKeys.pkg] ?? '',
        widget.episodes[i].url,
      ) ??
      false;

  void _toggle(int i) {
    if (_busy || _enqueued(i)) return;
    setState(() {
      if (!_selected.add(i)) _selected.remove(i);
    });
  }

  void _toggleAll() {
    if (_busy) return;
    setState(() {
      final selectable = [
        for (var i = 0; i < widget.episodes.length; i++)
          if (!_enqueued(i)) i,
      ];
      final allSelected =
          selectable.isNotEmpty && _selected.length == selectable.length;
      _selected.clear();
      if (!allSelected) _selected.addAll(selectable);
    });
  }

  Future<void> _submit() async {
    final enqueue = DownloadGateway.enqueue;
    if (enqueue == null || _busy || _selected.isEmpty) return;
    setState(() => _busy = true);
    var done = 0;
    Object? lastError;
    for (final i in _selected.toList()..sort()) {
      if (_enqueued(i)) continue;
      try {
        await enqueue(widget.paramsOf(widget.episodes[i]));
        done++;
      } on Object catch (e) {
        lastError = e;
      }
    }
    if (!mounted) return;
    final ok = done > 0 && lastError == null;
    showAppToast(
      context,
      ok
          ? FlutterI18n.translate(
              context,
              'player.batchEnqueued',
              translationParams: {'count': '$done'},
            )
          : friendlyError(context, lastError!),
      icon: ok ? Icons.check_circle_outline : Icons.error_outline,
      // 成功后会立刻 pop 弹层：Toast 要挂在根 Overlay 上继续显示。
      scope: ok ? AppToastScope.global : AppToastScope.local,
    );
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxGridHeight = size.height * 0.52;
    return ValueListenableBuilder<int>(
      valueListenable: DownloadGateway.version,
      builder: (context, _, _) {
        final selectableCount = [
          for (var i = 0; i < widget.episodes.length; i++)
            if (!_enqueued(i)) i,
        ].length;
        final allSelected =
            selectableCount > 0 && _selected.length == selectableCount;
        return SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: selectableCount == 0 ? null : _toggleAll,
                  style: TextButton.styleFrom(
                    foregroundColor: AppTokens.brandDeep,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    FlutterI18n.translate(
                      context,
                      allSelected ? 'player.deselectAll' : 'player.selectAll',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxGridHeight),
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: SliverEpisodeGrid.cellSpacing,
                    crossAxisSpacing: 10,
                    mainAxisExtent: SliverEpisodeGrid.cellHeight,
                  ),
                  itemCount: widget.episodes.length,
                  itemBuilder: (context, i) {
                    final enqueued = _enqueued(i);
                    final selected = _selected.contains(i);
                    final label = SliverEpisodeGrid.episodeLabel(
                      widget.episodes[i].title,
                      i,
                    );
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _toggle(i),
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected
                                ? AppTokens.playerMintSoft
                                : AppTokens.playerCellBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? AppTokens.brandDeep
                                  : AppTokens.playerLine,
                              width: selected ? 1.5 : 1,
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Text(
                                  label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: label.length > 6 ? 11 : 13,
                                    height: 1.15,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected
                                        ? AppTokens.brandDeep
                                        : AppTokens.textSecondary,
                                  ),
                                ),
                              ),
                              if (enqueued || selected)
                                Positioned(
                                  top: 3,
                                  right: 4,
                                  child: Icon(
                                    enqueued
                                        ? Icons.download_done
                                        : Icons.check_circle,
                                    size: 12,
                                    color: AppTokens.brandDeep,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: AppTokens.space3),
              Row(
                children: [
                  Text(
                    FlutterI18n.translate(
                      context,
                      'player.selectedCount',
                      translationParams: {'count': '${_selected.length}'},
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTokens.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTokens.brandDeep,
                      minimumSize: const Size(120, 38),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusButton,
                        ),
                      ),
                    ),
                    onPressed: _selected.isEmpty || _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            FlutterI18n.translate(
                              context,
                              'player.enqueueSelected',
                              translationParams: {
                                'count': '${_selected.length}',
                              },
                            ),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
