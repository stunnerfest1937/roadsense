import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../core/theme.dart';
import '../services/places_api.dart';

enum _Phase { idle, loading, results, empty, error }

/// Text field with live place suggestions underneath.
///
/// - searches [kPlaceSearchDebounceMs] after the last keystroke
/// - ignores replies to old queries (the user kept typing) and repeated queries
/// - the chosen [Place] (with coordinates) is reported through [onSelected];
///   editing the text afterwards clears it, so a route is never computed from
///   stale or free-typed text
class PlaceSearchField extends StatefulWidget {
  final String label;
  final String hint;
  final Place? selected;
  final ValueChanged<Place?> onSelected;
  final PlacesApi api;

  /// Where the user is, to rank nearby places first (optional).
  final LatLng? near;

  /// Shows a "use my location" button when given. Returns null if unavailable.
  final Future<Place?> Function()? onUseMyLocation;

  const PlaceSearchField({
    super.key,
    required this.label,
    this.hint = 'Search a place, e.g. VIT Pune',
    required this.selected,
    required this.onSelected,
    required this.api,
    this.near,
    this.onUseMyLocation,
  });

  @override
  State<PlaceSearchField> createState() => _PlaceSearchFieldState();
}

class _PlaceSearchFieldState extends State<PlaceSearchField> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  int _requestId = 0; // newest request wins
  String _lastQuery = '';
  _Phase _phase = _Phase.idle;
  List<Place> _results = [];
  String _error = '';
  bool _locating = false;
  Place? _reported; // last value this field sent through onSelected

  @override
  void initState() {
    super.initState();
    _text.text = widget.selected?.name ?? '';
    _reported = widget.selected;
    _focus.addListener(() => setState(() {})); // show/hide suggestions
  }

  @override
  void didUpdateWidget(PlaceSearchField old) {
    super.didUpdateWidget(old);
    // The parent changed the selection itself (e.g. the swap button):
    // show the new place in the box. Changes this field reported are ignored,
    // so clearing the selection while typing never wipes the typed text.
    if (!identical(widget.selected, old.selected) && !identical(widget.selected, _reported)) {
      _reported = widget.selected;
      _text.text = widget.selected?.name ?? '';
      _resetSearch();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _resetSearch() {
    _debounce?.cancel();
    _requestId++;
    _lastQuery = '';
    _phase = _Phase.idle;
    _results = [];
  }

  void _report(Place? p) {
    _reported = p;
    widget.onSelected(p);
  }

  void _onChanged(String value) {
    if (widget.selected != null && value != widget.selected!.name) {
      _report(null); // text no longer matches the chosen place
    }
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < kPlaceSearchMinChars) {
      setState(_resetSearch);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: kPlaceSearchDebounceMs), () => _search(q));
    setState(() {}); // update clear button
  }

  Future<void> _search(String q, {bool submit = false}) async {
    final normalized = q.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (!submit && normalized == _lastQuery && _phase != _Phase.error) return; // duplicate
    _lastQuery = normalized;
    final id = ++_requestId;
    setState(() => _phase = _Phase.loading);
    try {
      final places = await widget.api.search(q, near: widget.near, submit: submit);
      if (!mounted || id != _requestId) return; // a newer search is running
      setState(() {
        _results = places;
        _phase = places.isEmpty ? _Phase.empty : _Phase.results;
      });
    } on PlaceSearchException catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _error = e.message;
        _phase = _Phase.error;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _error = 'Search failed: $e';
        _phase = _Phase.error;
      });
    }
  }

  void _pick(Place p) {
    _text.text = p.name;
    _text.selection = TextSelection.collapsed(offset: p.name.length);
    setState(_resetSearch);
    _focus.unfocus();
    _report(p);
  }

  void _clear() {
    _text.clear();
    setState(_resetSearch);
    _report(null);
    _focus.requestFocus();
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final p = await widget.onUseMyLocation!();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) {
      _pick(p);
    } else {
      setState(() {
        _error = 'Could not get your location. Check that location is on.';
        _phase = _Phase.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final sel = widget.selected;
    final showPanel = _phase != _Phase.idle && (_focus.hasFocus || _phase == _Phase.error);

    Widget suffix;
    if (_phase == _Phase.loading || _locating) {
      suffix = const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
      );
    } else if (_text.text.isNotEmpty) {
      suffix = IconButton(tooltip: 'Clear ${widget.label}', icon: const Icon(Icons.close_rounded), onPressed: _clear);
    } else if (widget.onUseMyLocation != null) {
      suffix = IconButton(
        tooltip: 'Use my current location',
        icon: Icon(Icons.my_location_rounded, color: primary),
        onPressed: _useMyLocation,
      );
    } else {
      suffix = Icon(Icons.search_rounded, color: primary);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _text,
        focusNode: _focus,
        textInputAction: TextInputAction.search,
        textCapitalization: TextCapitalization.words,
        onChanged: _onChanged,
        onSubmitted: (v) {
          if (v.trim().length >= kPlaceSearchMinChars) {
            _debounce?.cancel();
            _focus.requestFocus();
            _search(v.trim(), submit: true);
          }
        },
        style: context.text.titleSmall?.copyWith(fontSize: 15),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          prefixIcon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: sel != null
                ? const Icon(Icons.check_circle_rounded, key: ValueKey('ok'), color: AppColors.success)
                : Icon(Icons.search_rounded, key: const ValueKey('search'), color: primary),
          ),
          suffixIcon: suffix,
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: showPanel
            ? Container(
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(
                  color: context.palette.card,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: context.palette.border),
                  boxShadow: AppShadows.card(context),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: _panel(context),
                ),
              )
            : sel != null
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                    child: Text(
                      sel.id == 'me' // its address already is the coordinates
                          ? 'Current GPS position · ${sel.address}'
                          : '${sel.address.isEmpty ? _kindLabel(sel.kind) : sel.address} · '
                              '${sel.lat.toStringAsFixed(4)}, ${sel.lon.toStringAsFixed(4)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall,
                    ),
                  )
                : const SizedBox(width: double.infinity),
      ),
    ]);
  }

  Widget _panel(BuildContext context) {
    switch (_phase) {
      case _Phase.loading:
        return ListTile(
          leading: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
          title: Text('Searching…', style: context.text.bodyMedium),
        );
      case _Phase.error:
        return ListTile(
          leading: const Icon(Icons.wifi_off_rounded, color: AppColors.danger),
          title: Text(_error, style: context.text.bodyMedium),
          trailing: TextButton(
            onPressed: _text.text.trim().length >= kPlaceSearchMinChars ? () => _search(_text.text.trim()) : null,
            child: const Text('Retry'),
          ),
        );
      case _Phase.empty:
        return ListTile(
          leading: Icon(Icons.search_off_rounded, color: context.palette.textSecondary),
          title: Text('No places found for "${_text.text.trim()}"', style: context.text.titleSmall),
          subtitle: const Text('Check the spelling or add the city, e.g. "Baner, Pune". '
              'Press the keyboard search key for a wider search.'),
        );
      case _Phase.results:
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: _results.length,
          separatorBuilder: (context, index) => const Divider(indent: 64, height: 1),
          itemBuilder: (context, i) {
            final p = _results[i];
            final color = _colorFor(p.kind);
            return ListTile(
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(_iconFor(p.kind), color: color, size: 20),
              ),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              // the place type goes in the subtitle so long names keep the full width
              subtitle: Text(
                p.address.isEmpty ? _kindLabel(p.kind) : '${_kindLabel(p.kind)} · ${p.address}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _pick(p),
            );
          },
        );
      case _Phase.idle:
        return const SizedBox.shrink();
    }
  }

  /// "bus_stop" -> "Bus stop".
  static String _kindLabel(String kind) {
    final k = kind.replaceAll('_', ' ').trim();
    return k.isEmpty ? 'Place' : '${k[0].toUpperCase()}${k.substring(1)}';
  }

  static Color _colorFor(String kind) {
    final icon = _iconFor(kind);
    if (icon == Icons.flight) return AppColors.secondary;
    if (icon == Icons.train || icon == Icons.directions_bus) return AppColors.rose;
    if (icon == Icons.school) return AppColors.warning;
    if (icon == Icons.location_city) return AppColors.primary;
    if (icon == Icons.add_road) return AppColors.noData;
    return AppColors.accent;
  }

  static IconData _iconFor(String kind) {
    if (kind.contains('aerodrome') || kind.contains('airport')) return Icons.flight;
    if (kind.contains('station') || kind.contains('railway') || kind.contains('halt')) return Icons.train;
    if (kind.contains('bus') || kind == 'stop') return Icons.directions_bus;
    if (kind.contains('college') || kind.contains('university') || kind.contains('school')) {
      return Icons.school;
    }
    if (kind.contains('hospital') || kind.contains('clinic')) return Icons.local_hospital;
    if (const ['city', 'town', 'village', 'suburb', 'locality', 'neighbourhood', 'administrative']
        .any(kind.contains)) {
      return Icons.location_city;
    }
    if (const ['primary', 'secondary', 'tertiary', 'trunk', 'residential', 'road'].any(kind.contains)) {
      return Icons.add_road;
    }
    return Icons.place;
  }
}
