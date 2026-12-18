import 'package:flutter/material.dart';

import '../services/file_image.dart';
import '../services/library.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';

/// İki fotoğrafı yan yana karşılaştırır; yakınlaştırma/kaydırma isteğe bağlı eşzamanlı.
class ComparePage extends StatefulWidget {
  final MediaItem a, b;
  const ComparePage({super.key, required this.a, required this.b});

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  final _shared = TransformationController();
  final _left = TransformationController();
  final _right = TransformationController();
  bool _sync = true;
  bool _swap = false;

  @override
  void dispose() {
    _shared.dispose();
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  Widget _pane(MediaItem m, TransformationController c) {
    final st = AppScope.of(context);
    return Column(children: [
      Expanded(
        child: ClipRect(
          child: FutureBuilder<String?>(
            future: m.resolvePath(),
            builder: (ctx, snap) {
              final path = snap.data;
              if (path == null) return const Center(child: CircularProgressIndicator());
              return InteractiveViewer(
                transformationController: c,
                maxScale: 12,
                child: Center(
                  child: EditedImage(
                    provider: mediaProvider(path, max: 3000),
                    edits: st.edits(m),
                    effects: true,
                    quality: FilterQuality.high,
                  ),
                ),
              );
            },
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(6),
        child: Text(m.name, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > MediaQuery.of(context).size.height;
    final first = _swap ? widget.b : widget.a;
    final second = _swap ? widget.a : widget.b;
    final panes = [
      Expanded(child: _pane(first, _sync ? _shared : _left)),
      Container(width: wide ? 2 : null, height: wide ? null : 2, color: Colors.white24),
      Expanded(child: _pane(second, _sync ? _shared : _right)),
    ];
    return Scaffold(
      backgroundColor: const Color(0xFF111114),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111114),
        foregroundColor: Colors.white,
        title: const Text('Karşılaştır'),
        actions: [
          Row(children: [
            const Text('Eşzamanlı yakınlaştır', style: TextStyle(color: Colors.white70)),
            Switch(value: _sync, onChanged: (v) => setState(() => _sync = v)),
          ]),
          IconButton(
            tooltip: 'Yer değiştir',
            onPressed: () => setState(() => _swap = !_swap),
            icon: const Icon(Icons.swap_horiz),
          ),
          IconButton(
            tooltip: 'Sığdır',
            onPressed: () {
              _shared.value = Matrix4.identity();
              _left.value = Matrix4.identity();
              _right.value = Matrix4.identity();
            },
            icon: const Icon(Icons.fit_screen),
          ),
        ],
      ),
      body: wide ? Row(children: panes) : Column(children: panes),
    );
  }
}
