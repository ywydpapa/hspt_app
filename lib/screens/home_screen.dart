import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../services/api_client.dart';
import 'project_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.apiClient,
    required this.user,
    required this.onLogout,
    this.mapTileProvider,
  });

  final HsptApiClient apiClient;
  final Map<String, dynamic> user;
  final VoidCallback onLogout;
  final TileProvider? mapTileProvider;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  bool _isLoading = true;
  String? _errorMessage;

  List<Map<String, dynamic>> _projects = [];
  List<Map<String, dynamic>> _switchboards = [];
  List<Map<String, dynamic>> _telemetry = [];
  List<Map<String, dynamic>> _maintenance = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        widget.apiClient.fetchProjects(),
        widget.apiClient.fetchSwitchboards(),
        widget.apiClient.fetchTelemetry(),
        widget.apiClient.fetchMaintenance(),
      ]);
      if (!mounted) return;
      setState(() {
        _projects = results[0];
        _switchboards = results[1];
        _telemetry = results[2];
        _maintenance = results[3];
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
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
          _isLoading = false;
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

  Widget _buildEmpty(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF687386)),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _switchboardsForProject(Map<String, dynamic> project) {
    final projectId = project['id']?.toString();
    final projectCode = project['code']?.toString();
    return _switchboards.where((sb) {
      final sbProjectId = sb['project_id']?.toString();
      if (projectId != null && sbProjectId != null) {
        return sbProjectId == projectId;
      }
      final sbProjectCode = sb['project_code']?.toString();
      if (projectCode != null && sbProjectCode != null) {
        return sbProjectCode == projectCode;
      }
      return false;
    }).toList();
  }

  void _openProjectDetail(Map<String, dynamic> project) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ProjectDetailScreen(
          apiClient: widget.apiClient,
          project: project,
          initialSwitchboards: _switchboardsForProject(project),
          onLogout: widget.onLogout,
          tileProvider: widget.mapTileProvider,
        ),
      ),
    );
  }

  Widget _buildCurrentTab() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_errorMessage!, style: const TextStyle(color: Color(0xFFA52B23))),
              const SizedBox(height: 12),
              FilledButton(onPressed: _loadAll, child: const Text('다시 시도')),
            ],
          ),
        ),
      );
    }

    switch (_selectedIndex) {
      case 0:
        if (_projects.isEmpty) return _buildEmpty('등록된 모니터링 프로젝트가 없습니다.');
        return RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _projects.length,
            itemBuilder: (context, index) {
              final p = _projects[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  onTap: () => _openProjectDetail(p),
                  title: Text('${p['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '코드: ${p['code'] ?? '-'}\n위치: ${p['location_name'] ?? '미지정'} · 역할: ${p['role'] ?? '-'}',
                  ),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildStatusBadge('${p['status'] ?? 'ACTIVE'}'),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, color: Color(0xFF687386)),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      case 1:
        if (_switchboards.isEmpty) return _buildEmpty('등록된 스마트 수배전반이 없습니다.');
        return RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _switchboards.length,
            itemBuilder: (context, index) {
              final s = _switchboards[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  title: Text('${s['panel_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '${s['panel_code'] ?? ''} · ${s['panel_type'] ?? ''}\n'
                    '정격: ${s['rated_voltage'] ?? '-'} / ${s['rated_current'] ?? '-'} · ${s['location_name'] ?? '-'}',
                  ),
                  isThreeLine: true,
                  trailing: _buildStatusBadge('${s['status'] ?? 'NORMAL'}'),
                ),
              );
            },
          ),
        );
      case 2:
        if (_telemetry.isEmpty) return _buildEmpty('수집된 계측 데이터가 없습니다.');
        return RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _telemetry.length,
            itemBuilder: (context, index) {
              final t = _telemetry[index];
              final vibChanged = t['vibration_changed'] == true;
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${t['panel_name'] ?? t['panel_code'] ?? ''}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                          ),
                          _buildStatusBadge(vibChanged ? '진동 변화 감지' : '${t['status'] ?? 'NORMAL'}'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '전압: ${t['voltage'] ?? '-'} V · 전력량: ${t['energy_kwh'] ?? '-'} kWh\n'
                        '진동: ${t['vibration_value'] ?? '-'} · 온도: ${t['temperature_c'] ?? '-'} °C',
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      default:
        if (_maintenance.isEmpty) return _buildEmpty('등록된 유지보수 이력이 없습니다.');
        return RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _maintenance.length,
            itemBuilder: (context, index) {
              final m = _maintenance[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  title: Text('${m['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '[${m['project_code'] ?? ''}] ${m['maintenance_type'] ?? ''}\n'
                    '예정일: ${m['scheduled_date'] ?? '-'} · 점검자: ${m['inspector_name'] ?? '미지정'}',
                  ),
                  isThreeLine: true,
                  trailing: _buildStatusBadge('${m['status'] ?? 'SCHEDULED'}'),
                ),
              );
            },
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullName = widget.user['full_name'] ?? widget.user['username'] ?? '';
    final isWide = MediaQuery.of(context).size.width >= 760;

    const destinations = [
      NavigationDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder), label: '프로젝트'),
      NavigationDestination(icon: Icon(Icons.electrical_services_outlined), selectedIcon: Icon(Icons.electrical_services), label: '수배전반'),
      NavigationDestination(icon: Icon(Icons.bolt_outlined), selectedIcon: Icon(Icons.bolt), label: '계측'),
      NavigationDestination(icon: Icon(Icons.build_outlined), selectedIcon: Icon(Icons.build), label: '유지보수'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('HSPT 모니터링 · $fullName'),
        actions: [
          IconButton(
            onPressed: _loadAll,
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: widget.onLogout,
            tooltip: '로그아웃',
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
                  labelType: NavigationRailLabelType.all,
                  destinations: destinations
                      .map((d) => NavigationRailDestination(icon: d.icon, selectedIcon: d.selectedIcon, label: Text(d.label)))
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _buildCurrentTab()),
              ],
            )
          : _buildCurrentTab(),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
              destinations: destinations,
            ),
    );
  }
}
