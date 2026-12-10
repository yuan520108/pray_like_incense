import 'package:flutter/material.dart';
import '../core/app_theme.dart';
import '../services/activities_service.dart';
import '../services/api_client.dart';
import '../services/media_service.dart';
import 'activity_form.dart';

class ActivitiesPanel extends StatefulWidget {
  final int tribeCode;
  final ActivitiesService service;
  final MediaService mediaService;
  const ActivitiesPanel({
    super.key,
    required this.tribeCode,
    required this.service,
    required this.mediaService,
  });
  @override
  State<ActivitiesPanel> createState() => _ActivitiesPanelState();
}

class _ActivitiesPanelState extends State<ActivitiesPanel> {
  List<TribeActivity> _items = [];
  final List<int> _pageStarts = [1];
  int _index = 0;
  int _backendPage = 1;
  bool _hasNext = false;
  bool _loading = false;
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load(1);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load(int page, {bool refresh = false, int? index}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.getPage(
        tribeCode: widget.tribeCode,
        page: page,
      );
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _backendPage = result.page;
        _hasNext = result.hasNext;
        if (refresh) {
          _pageStarts.clear();
          _pageStarts.add(1);
          _index = 0;
        } else if (index != null) {
          _index = index;
        }
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ActivityForm(
          service: widget.service,
          mediaService: widget.mediaService,
        ),
      ),
    );
    if (mounted && created == true) _load(1, refresh: true);
  }

  String _url(String path) =>
      Uri.parse(ApiClient.baseUrl).resolve(path).toString();
  void _showImage(String url) => showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      child: Stack(
        children: [
          InteractiveViewer(
            child: Image.network(
              _url(url),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Unable to load image'),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton(
              tooltip: 'Close image',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _card(TribeActivity item) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: appCard,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundImage: item.creator?.avatarUrl == null
                  ? null
                  : NetworkImage(_url(item.creator!.avatarUrl!)),
              child: item.creator?.avatarUrl == null
                  ? const Icon(Icons.person)
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.creator?.displayName ?? 'Unknown',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Text(item.status, style: const TextStyle(fontSize: 12)),
          ],
        ),
        if (item.publishedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              item.publishedAt!.toLocal().toString().split('.').first,
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ),
        if (item.coverImageUrl != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: GestureDetector(
              onTap: () => _showImage(item.coverImageUrl!),
              child: Image.network(
                _url(item.coverImageUrl!),
                width: double.infinity,
                height: 180,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          item.title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text('${item.eventDate}  ${item.eventClock}'),
        const SizedBox(height: 6),
        Text(item.location),
        _ActivityDescription(
          key: ValueKey(item.id),
          activity: item,
          service: widget.service,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final url in item.imageUrls.where(
              (url) => url != item.coverImageUrl,
            ))
              GestureDetector(
                onTap: () => _showImage(url),
                child: Image.network(
                  _url(url),
                  width: 90,
                  height: 90,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _load(1, refresh: true),
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(_error!, style: const TextStyle(color: appGold)),
                      TextButton(
                        onPressed: () => _load(_pageStarts[_index]),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              if (!_loading && _items.isEmpty && _error == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No activities yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ..._items.map(_card),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: _loading || _index == 0
                          ? null
                          : () => _load(
                              _pageStarts[_index - 1],
                              index: _index - 1,
                            ),
                      child: const Text(
                        'Previous',
                        style: TextStyle(color: appGold),
                      ),
                    ),
                    Text(
                      'Page ${_index + 1}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    TextButton(
                      onPressed: _loading || !_hasNext
                          ? null
                          : () {
                              final next = _index + 1;
                              if (_pageStarts.length <= next) {
                                _pageStarts.add(_backendPage + 1);
                              }
                              _load(_pageStarts[next], index: next);
                            },
                      child: const Text(
                        'Next',
                        style: TextStyle(color: appGold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 12, bottom: 12),
          child: IconButton(
            tooltip: 'Create activity',
            onPressed: _loading ? null : _create,
            icon: const Icon(Icons.add_circle, color: appGold, size: 36),
          ),
        ),
      ),
    ],
  );
}

class _ActivityDescription extends StatefulWidget {
  final TribeActivity activity;
  final ActivitiesService service;
  const _ActivityDescription({
    super.key,
    required this.activity,
    required this.service,
  });
  @override
  State<_ActivityDescription> createState() => _ActivityDescriptionState();
}

class _ActivityDescriptionState extends State<_ActivityDescription> {
  late Future<TribeActivity> _detail = widget.service.getActivity(
    widget.activity.id,
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<TribeActivity>(
    future: _detail,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton.icon(
          onPressed: () => setState(
            () => _detail = widget.service.getActivity(widget.activity.id),
          ),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry description'),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      final text = snapshot.data?.description;
      return text == null || text.isEmpty
          ? const SizedBox.shrink()
          : Padding(padding: const EdgeInsets.only(top: 10), child: Text(text));
    },
  );
}
