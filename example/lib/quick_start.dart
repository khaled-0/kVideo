import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kvideo/kvideo.dart';

void main() => runApp(const MaterialApp(home: QuickStart()));

class QuickStart extends StatefulWidget {
  const QuickStart({super.key});

  @override
  State<QuickStart> createState() => _QuickStartState();
}

class _QuickStartState extends State<QuickStart> {
  final _controller = PlayerController();
  late final Future<void> _ready;
  String? _commandError;

  @override
  void initState() {
    super.initState();
    _ready = _controller.initialize(
      configuration: PlayerConfiguration(initializeIMA: false),
    );
  }

  Future<void> _run(Future<void> Function() command) async {
    setState(() => _commandError = null);
    try {
      await command();
    } catch (error) {
      if (mounted) setState(() => _commandError = error.toString());
    }
  }

  @override
  void dispose() {
    // Let initialization settle before releasing the native controller.
    unawaited(
      _ready.whenComplete(_controller.dispose).catchError((Object error) {
        debugPrint('Player cleanup: $error');
      }),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('kVideo quick start')),
      body: FutureBuilder<void>(
        future: _ready,
        builder: (context, ready) {
          if (ready.hasError) return Center(child: Text('${ready.error}'));
          if (ready.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }

          return ListView(
            children: [
              AspectRatio(aspectRatio: 16 / 9, child: PlayerView(_controller)),
              ValueListenableBuilder<PlaybackStatus>(
                valueListenable: _controller.state.status,
                builder: (context, status, child) => Wrap(
                  children: [
                    TextButton(
                      onPressed: () => _run(
                        () => _controller.play(
                          Media(
                            url:
                                'https://storage.googleapis.com/gvabox/media/samples/stock.mp4',
                          ),
                        ),
                      ),
                      child: const Text('Play sample'),
                    ),
                    TextButton(
                      onPressed: switch (status) {
                        PlaybackStatus.playing => () => _run(_controller.pause),
                        PlaybackStatus.paused => () => _run(_controller.resume),
                        _ => null,
                      },
                      child: Text(
                        status == PlaybackStatus.playing ? 'Pause' : 'Resume',
                      ),
                    ),
                    Chip(label: Text(status.name)),
                  ],
                ),
              ),
              ValueListenableBuilder<String?>(
                valueListenable: _controller.state.error,
                builder: (context, error, child) =>
                    Text(_commandError ?? error ?? ''),
              ),
            ],
          );
        },
      ),
    );
  }
}
