import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/api_client.dart';

class ProjectDetailScreen extends StatefulWidget {
  const ProjectDetailScreen({
    super.key,
    required this.apiClient,
    required this.project,
    required this.initialSwitchboards,
    required this.onLogout,
    this.tileProvider,
  });

  final HsptApiClient apiClient;
  final Map<String, dynamic> project;
  final List<Map<String, dynamic>> initialSwitchboards;
  final VoidCallback onLogout;
  final TileProvider? tileProvider;

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  final MapController _mapController = MapController();

  late Map<String, dynamic> _project;
  late List<Map<String, dynamic>> _switchboards;
  bool _isRefreshing = false;
  bool _isMapReady = false;
  String? _errorMessage;
  int? _selectedSwitchboardIndex;

  @override
  void initState() {
    super.initState();
    _project = Map<String, dynamic>.from(widget.project);
    _switchboards = List<Map<String, dynamic>>.from(widget.initialSwitchboards);
    _selectFirstLocatedSwitchboard();
    _refreshDetail();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _selectFirstLocatedSwitchboard() {
    for (var i = 0; i < _switchboards.length; i++) {
      if (_parseDouble(_switchboards[i]['latitude']) != null &&
          _parseDouble(_switchboards[i]['longitude']) != null) {
        _selectedSwitchboardIndex = i;
        return;
      }
    }
    _selectedSwitchboardIndex = _switchboards.isNotEmpty ? 0 : null;
  }

  int? _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  double? _parseDouble(dynamic value) {
    if (value is double) return value.isFinite ? value : null;
    if (value is int) return value.toDouble();
    if (value is num) {
      final d = value.toDouble();
      return d.isFinite ? d : null;
    }
    if (value is String) {
      final d = double.tryParse(value.trim());
      return (d != null && d.isFinite) ? d : null;
    }
    return null;
  }

  String _textOrFallback(dynamic value, [String fallback = '-']) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  Future<void> _refreshDetail() async {
    final projectId = _parseInt(_project['id']);
    if (projectId == null) return;

    setState(() {
      _isRefreshing = true;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        widget.apiClient.fetchProject(projectId),
        widget.apiClient.fetchSwitchboards(projectId: projectId),
      ]);
      if (!mounted) return;
      final fetchedProject = results[0] as Map<String, dynamic>;
      final fetchedSwitchboards = results[1] as List<Map<String, dynamic>>;

      setState(() {
        _project = {
          ..._project,
          ...fetchedProject,
        };
        _switchboards = fetchedSwitchboards;
        if (_selectedSwitchboardIndex == null ||
            _selectedSwitchboardIndex! >= _switchboards.length) {
          _selectFirstLocatedSwitchboard();
        }
      });

      if (_isMapReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fitAllPoints();
        });
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        if (mounted) {
          Navigator.of(context).pop();
        }
        widget.onLogout();
        return;
      }
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'NORMAL':
      case 'ACTIVE':
      case 'COMPLETED':
        return const Color(0xFF1D7A42);
      case 'WARNING':
      case 'PLANNING':
      case 'SCHEDULED':
      case 'MAINTENANCE':
      case 'IN_PROGRESS':
        return const Color(0xFF9A6700);
      case 'FAULT':
        return const Color(0xFFA52B23);
      default:
        return const Color(0xFF4B576B);
    }
  }

  Widget _buildStatusBadge(String label) {
    final color = _statusColor(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }

  Future<void> _copyCoordinates(double lat, double lng, String label) async {
    final coords = '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
    await Clipboard.setData(ClipboardData(text: coords));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label 좌표를 복사했습니다: $coords'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatPeriod(dynamic startDate, dynamic endDate) {
    final start = _textOrFallback(startDate, '');
    final end = _textOrFallback(endDate, '');
    if (start.isEmpty && end.isEmpty) return '미지정';
    if (start.isNotEmpty && end.isNotEmpty) return '$start ~ $end';
    if (start.isNotEmpty) return '$start ~';
    return '~ $end';
  }

  String _formatCoords(double? lat, double? lng) {
    if (lat == null || lng == null) return '미등록';
    return '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
  }

  List<_PlottedMarker> _buildCoordinateMarkers() {
    final markers = <_PlottedMarker>[];
    for (var i = 0; i < _switchboards.length; i++) {
      final sb = _switchboards[i];
      final lat = _parseDouble(sb['latitude']);
      final lng = _parseDouble(sb['longitude']);
      if (lat != null && lng != null) {
        markers.add(
          _PlottedMarker(
            switchboardIndex: i,
            label: _textOrFallback(sb['panel_code'], _textOrFallback(sb['panel_name'], 'SW-${i + 1}')),
            name: _textOrFallback(sb['panel_name'], '수배전반'),
            locationName: _textOrFallback(sb['location_name'], '위치 미지정'),
            status: _textOrFallback(sb['status'], 'NORMAL'),
            point: LatLng(lat, lng),
          ),
        );
      }
    }
    return markers;
  }

  List<LatLng> _allPoints() {
    final markers = _buildCoordinateMarkers();
    final projectLat = _parseDouble(_project['latitude']);
    final projectLng = _parseDouble(_project['longitude']);
    return [
      if (projectLat != null && projectLng != null) LatLng(projectLat, projectLng),
      for (final m in markers) m.point,
    ];
  }

  void _fitAllPoints() {
    if (!_isMapReady) return;
    final points = _allPoints();
    if (points.isEmpty) return;
    if (points.length == 1) {
      _mapController.move(points.first, 16.0);
    } else {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(48),
          maxZoom: 17.0,
        ),
      );
    }
  }

  void _focusPoint(LatLng point) {
    if (!_isMapReady) return;
    final targetZoom = math.max(_mapController.camera.zoom, 17.0);
    _mapController.move(point, targetZoom);
  }

  void _zoomBy(double delta) {
    if (!_isMapReady) return;
    final nextZoom = (_mapController.camera.zoom + delta).clamp(3.0, 19.0);
    _mapController.move(_mapController.camera.center, nextZoom);
  }

  Widget _buildProjectInfoCard() {
    final code = _textOrFallback(_project['code']);
    final name = _textOrFallback(_project['name'], '프로젝트');
    final status = _textOrFallback(_project['status'], 'ACTIVE');
    final role = _textOrFallback(_project['role'], '');
    final description = _textOrFallback(_project['description'], '');
    final locationName = _textOrFallback(_project['location_name'], '미지정');
    final lat = _parseDouble(_project['latitude']);
    final lng = _parseDouble(_project['longitude']);
    final period = _formatPeriod(_project['start_date'], _project['end_date']);
    final createdAt = _textOrFallback(_project['created_at'], '');
    final updatedAt = _textOrFallback(_project['updated_at'], '');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2457C5).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    code,
                    style: const TextStyle(
                      color: Color(0xFF2457C5),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _buildStatusBadge(status),
                if (role.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F6FB),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '역할: $role',
                      style: const TextStyle(
                        color: Color(0xFF4B576B),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Text(
              name,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                description,
                style: const TextStyle(color: Color(0xFF4B576B), height: 1.45),
              ),
            ],
            const Divider(height: 24),
            _InfoRow(
              icon: Icons.place_outlined,
              label: '등록 위치',
              value: locationName,
            ),
            const SizedBox(height: 8),
            _InfoRow(
              icon: Icons.my_location_outlined,
              label: '위치 좌표',
              value: _formatCoords(lat, lng),
              trailing: (lat != null && lng != null)
                  ? IconButton(
                      onPressed: () => _copyCoordinates(lat, lng, name),
                      icon: const Icon(Icons.copy, size: 18),
                      tooltip: '좌표 복사',
                      visualDensity: VisualDensity.compact,
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            _InfoRow(
              icon: Icons.date_range_outlined,
              label: '사업 기간',
              value: period,
            ),
            if (createdAt.isNotEmpty) ...[
              const SizedBox(height: 8),
              _InfoRow(
                icon: Icons.event_available_outlined,
                label: '등록 일시',
                value: createdAt,
              ),
            ],
            if (updatedAt.isNotEmpty) ...[
              const SizedBox(height: 8),
              _InfoRow(
                icon: Icons.update_outlined,
                label: '수정 일시',
                value: updatedAt,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLocationMapCard() {
    final markers = _buildCoordinateMarkers();
    final projectLat = _parseDouble(_project['latitude']);
    final projectLng = _parseDouble(_project['longitude']);
    final projectPoint =
        (projectLat != null && projectLng != null) ? LatLng(projectLat, projectLng) : null;
    final allPoints = [
      ?projectPoint,
      for (final m in markers) m.point,
    ];

    if (allPoints.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: const [
              Icon(Icons.map_outlined, color: Color(0xFF687386)),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  '좌표(위도·경도)가 등록된 위치 정보가 없어 아래 설치 위치 목록만 표시합니다.',
                  style: TextStyle(color: Color(0xFF687386), fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final selectedMarker = markers.cast<_PlottedMarker?>().firstWhere(
          (m) => m?.switchboardIndex == _selectedSwitchboardIndex,
          orElse: () => null,
        );

    final mapMarkers = <Marker>[
      if (projectPoint != null)
        Marker(
          point: projectPoint,
          width: 120,
          height: 58,
          alignment: Alignment.topCenter,
          child: _buildProjectPin(
            label: _textOrFallback(_project['code'], '프로젝트'),
          ),
        ),
      for (final marker in markers)
        Marker(
          point: marker.point,
          width: 112,
          height: 56,
          alignment: Alignment.topCenter,
          child: _buildSwitchboardPin(
            marker: marker,
            isSelected: marker.switchboardIndex == _selectedSwitchboardIndex,
            onTap: () {
              setState(() {
                _selectedSwitchboardIndex = marker.switchboardIndex;
              });
              _focusPoint(marker.point);
            },
          ),
        ),
    ];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                const Icon(Icons.map_outlined, size: 20, color: Color(0xFF2457C5)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '수배전반 위치 지도',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '좌표 등록 ${markers.length}/${_switchboards.length}',
                  style: const TextStyle(color: Color(0xFF687386), fontSize: 12),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: _fitAllPoints,
                  tooltip: '전체 위치 보기',
                  icon: const Icon(Icons.center_focus_strong, size: 19),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          SizedBox(
            height: 280,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: allPoints.first,
                    initialZoom: 16.0,
                    initialCameraFit: allPoints.length >= 2
                        ? CameraFit.coordinates(
                            coordinates: allPoints,
                            padding: const EdgeInsets.all(48),
                            maxZoom: 17.0,
                          )
                        : null,
                    minZoom: 3.0,
                    maxZoom: 19.0,
                    onMapReady: () {
                      _isMapReady = true;
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.hspt.mon.hspt_app',
                      maxNativeZoom: 19,
                      tileProvider: widget.tileProvider,
                    ),
                    MarkerLayer(markers: mapMarkers),
                    SimpleAttributionLayer.singleLink(
                      text: '© OpenStreetMap contributors',
                    ),
                  ],
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: Card(
                    margin: EdgeInsets.zero,
                    elevation: 2,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => _zoomBy(1),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(Icons.add, size: 18),
                          ),
                        ),
                        const Divider(height: 1, thickness: 1),
                        InkWell(
                          onTap: () => _zoomBy(-1),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(Icons.remove, size: 18),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (selectedMarker != null)
            Container(
              color: const Color(0xFFF3F6FB),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.place, size: 18, color: _statusColor(selectedMarker.status)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${selectedMarker.name} (${selectedMarker.label}) · ${selectedMarker.locationName}\n'
                      '좌표: ${selectedMarker.point.latitude.toStringAsFixed(6)}, ${selectedMarker.point.longitude.toStringAsFixed(6)}',
                      style: const TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _copyCoordinates(
                      selectedMarker.point.latitude,
                      selectedMarker.point.longitude,
                      selectedMarker.name,
                    ),
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('복사'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProjectPin({required String label}) {
    return IgnorePointer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF2457C5),
              borderRadius: BorderRadius.circular(4),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1)),
              ],
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: const Color(0xFF2457C5),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
              ],
            ),
            child: const Icon(Icons.apartment, size: 16, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchboardPin({
    required _PlottedMarker marker,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final color = _statusColor(marker.status);
    final size = isSelected ? 28.0 : 22.0;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFF102A63) : Colors.white.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: isSelected ? const Color(0xFF102A63) : color.withValues(alpha: 0.6),
              ),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1)),
              ],
            ),
            child: Text(
              marker.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isSelected ? Colors.white : const Color(0xFF1D2433),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? const Color(0xFF102A63) : Colors.white,
                width: isSelected ? 3 : 2,
              ),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
              ],
            ),
            child: const Icon(Icons.bolt, size: 13, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchboardCard(int index, Map<String, dynamic> sb) {
    final isSelected = _selectedSwitchboardIndex == index;
    final panelName = _textOrFallback(sb['panel_name'], '수배전반');
    final panelCode = _textOrFallback(sb['panel_code']);
    final panelType = _textOrFallback(sb['panel_type']);
    final status = _textOrFallback(sb['status'], 'NORMAL');
    final locationName = _textOrFallback(sb['location_name'], '설치 위치 미지정');
    final lat = _parseDouble(sb['latitude']);
    final lng = _parseDouble(sb['longitude']);
    final ratedVoltage = _textOrFallback(sb['rated_voltage']);
    final ratedCurrent = _textOrFallback(sb['rated_current']);
    final manufacturer = _textOrFallback(sb['manufacturer'], '');
    final installedDate = _textOrFallback(sb['installed_date'], '');
    final notes = _textOrFallback(sb['notes'], '');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isSelected
            ? const BorderSide(color: Color(0xFF2457C5), width: 1.8)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            _selectedSwitchboardIndex = index;
          });
          if (lat != null && lng != null) {
            _focusPoint(LatLng(lat, lng));
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      panelName,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  _buildStatusBadge(status),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$panelCode · $panelType',
                style: const TextStyle(color: Color(0xFF687386), fontSize: 13),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F6FB),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.place_outlined, size: 18, color: Color(0xFF2457C5)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            locationName,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (lat != null && lng != null)
                                ? '좌표: ${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}'
                                : '좌표: 미등록',
                            style: const TextStyle(color: Color(0xFF687386), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (lat != null && lng != null)
                      IconButton(
                        onPressed: () => _copyCoordinates(lat, lng, panelName),
                        icon: const Icon(Icons.copy, size: 18),
                        tooltip: '좌표 복사',
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '정격: $ratedVoltage / $ratedCurrent'
                '${manufacturer.isNotEmpty ? ' · 제조사: $manufacturer' : ''}'
                '${installedDate.isNotEmpty ? ' · 설치일: $installedDate' : ''}',
                style: const TextStyle(color: Color(0xFF4B576B), fontSize: 12.5),
              ),
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '비고: $notes',
                  style: const TextStyle(color: Color(0xFF687386), fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final projectName = _textOrFallback(_project['name'], '프로젝트 상세');

    return Scaffold(
      appBar: AppBar(
        title: Text(projectName),
        actions: [
          IconButton(
            onPressed: _isRefreshing ? null : _refreshDetail,
            tooltip: '새로고침',
            icon: _isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshDetail,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_errorMessage != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF0EF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '최신 정보를 불러오지 못했습니다: $_errorMessage',
                      style: const TextStyle(color: Color(0xFFA52B23), fontSize: 13),
                    ),
                  ),
                ],
                const Padding(
                  padding: EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    '프로젝트 등록 내용',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                _buildProjectInfoCard(),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    '수배전반 위치 (${_switchboards.length}개)',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                _buildLocationMapCard(),
                const SizedBox(height: 12),
                if (_switchboards.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        '이 프로젝트에 등록된 수배전반이 없습니다.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF687386)),
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < _switchboards.length; i++)
                    _buildSwitchboardCard(i, _switchboards[i]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: const Color(0xFF687386)),
        const SizedBox(width: 8),
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFF687386), fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _PlottedMarker {
  const _PlottedMarker({
    required this.switchboardIndex,
    required this.label,
    required this.name,
    required this.locationName,
    required this.status,
    required this.point,
  });

  final int switchboardIndex;
  final String label;
  final String name;
  final String locationName;
  final String status;
  final LatLng point;
}
