import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/app_state_provider.dart';
import '../utils/battery_optimization_helper.dart';

/// Home Screen - Single Page UI for the ExecTracker app
///
/// Displays:
/// - Login button (if not authenticated)
/// - User info and logout button
/// - Tracking status toggle
/// - Sync status and manual sync button
/// - Location statistics
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // Request battery optimization exemption on first run
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BatteryOptimizationHelper.requestExemption();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A2E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF16213E),
        title: const Text(
          'ExecTracker',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: () {
              context.read<AppStateProvider>().refresh();
            },
          ),
        ],
      ),
      body: Consumer<AppStateProvider>(
        builder: (context, state, child) {
          if (state.isLoading) {
            return const Center(
              child: CircularProgressIndicator(
                color: Color(0xFF0F4C75),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () => state.refresh(),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Auth Card
                  _buildAuthCard(context, state),

                  const SizedBox(height: 16),

                  // Tracking Card (only if authenticated)
                  if (state.isAuthenticated) ...[
                    _buildTrackingCard(context, state),
                    const SizedBox(height: 16),
                    _buildSyncCard(context, state),
                    const SizedBox(height: 16),
                    _buildStatsCard(context, state),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Authentication card - Login/Logout
  Widget _buildAuthCard(BuildContext context, AppStateProvider state) {
    return Card(
      color: const Color(0xFF16213E),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(
              state.isAuthenticated ? Icons.account_circle : Icons.login,
              size: 64,
              color: state.isAuthenticated
                  ? const Color(0xFF00C853)
                  : const Color(0xFF0F4C75),
            ),
            const SizedBox(height: 12),
            Text(
              state.isAuthenticated
                  ? 'Welcome, ${state.userName ?? "Executive"}'
                  : 'Salesforce Login Required',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            if (state.isAuthenticated && state.userId != null) ...[
              const SizedBox(height: 4),
              Text(
                'ID: ${state.userId}',
                style: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: state.isLoading
                    ? null
                    : () async {
                        if (state.isAuthenticated) {
                          final confirm = await _showLogoutConfirmation(context);
                          if (confirm == true) {
                            await state.logout();
                          }
                        } else {
                          final success = await state.login();
                          if (!success && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Login failed. Please try again.'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: state.isAuthenticated
                      ? Colors.red[700]
                      : const Color(0xFF0F4C75),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  state.isAuthenticated ? 'LOGOUT' : 'LOGIN WITH SALESFORCE',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tracking status card with toggle
  Widget _buildTrackingCard(BuildContext context, AppStateProvider state) {
    return Card(
      color: const Color(0xFF16213E),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Location Tracking',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: state.isTracking
                                ? const Color(0xFF00C853)
                                : Colors.grey,
                            boxShadow: state.isTracking
                                ? [
                                    BoxShadow(
                                      color: const Color(0xFF00C853).withAlpha(128),
                                      blurRadius: 8,
                                      spreadRadius: 2,
                                    )
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          state.isTracking ? 'ACTIVE' : 'INACTIVE',
                          style: TextStyle(
                            color: state.isTracking
                                ? const Color(0xFF00C853)
                                : Colors.grey,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Transform.scale(
                  scale: 1.2,
                  child: Switch(
                    value: state.isTracking,
                    onChanged: state.isLoading
                        ? null
                        : (value) async {
                            final success = await state.toggleTracking();
                            if (!success && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Failed to start tracking. Please check location permissions.',
                                  ),
                                  backgroundColor: Colors.orange,
                                ),
                              );
                            }
                          },
                    activeColor: const Color(0xFF00C853),
                    activeTrackColor: const Color(0xFF00C853).withAlpha(128),
                    inactiveThumbColor: Colors.grey,
                    inactiveTrackColor: Colors.grey[800],
                  ),
                ),
              ],
            ),
            if (state.lastLatitude != null && state.lastLongitude != null) ...[
              const Divider(color: Colors.grey, height: 32),
              Row(
                children: [
                  const Icon(Icons.location_on, color: Color(0xFF0F4C75), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Last Location',
                          style: TextStyle(color: Colors.grey[400], fontSize: 12),
                        ),
                        Text(
                          '${state.lastLatitude!.toStringAsFixed(6)}, ${state.lastLongitude!.toStringAsFixed(6)}',
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                        ),
                        if (state.lastLocationTime != null)
                          Text(
                            _formatTime(state.lastLocationTime!),
                            style: TextStyle(color: Colors.grey[500], fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Sync status card
  Widget _buildSyncCard(BuildContext context, AppStateProvider state) {
    return Card(
      color: const Color(0xFF16213E),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Sync Status',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (state.isSyncing)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF0F4C75),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1A1A2E),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildStatItem(
                    'Pending',
                    state.unsyncedCount.toString(),
                    state.unsyncedCount > 0 ? Colors.orange : Colors.green,
                  ),
                  Container(
                    width: 1,
                    height: 40,
                    color: Colors.grey[700],
                  ),
                  _buildStatItem(
                    'Total',
                    state.totalRecords.toString(),
                    const Color(0xFF0F4C75),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: (state.isSyncing || state.unsyncedCount == 0)
                    ? null
                    : () async {
                        final result = await state.syncNow();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                result.success
                                    ? 'Synced ${result.synced} records successfully!'
                                    : 'Sync: ${result.synced} sent, ${result.failed} failed',
                              ),
                              backgroundColor:
                                  result.success ? Colors.green : Colors.orange,
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.sync),
                label: Text(state.isSyncing ? 'SYNCING...' : 'SYNC NOW'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F4C75),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey[700],
                  disabledForegroundColor: Colors.grey[500],
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Statistics card
  Widget _buildStatsCard(BuildContext context, AppStateProvider state) {
    return Card(
      color: const Color(0xFF16213E),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Battery Optimization',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'For reliable background tracking, disable battery optimization for this app.',
              style: TextStyle(color: Colors.grey[400], fontSize: 13),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  BatteryOptimizationHelper.openSettings();
                },
                icon: const Icon(Icons.battery_saver),
                label: const Text('OPEN BATTERY SETTINGS'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFF0F4C75)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: Colors.grey[400],
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);

    if (diff.inSeconds < 60) {
      return 'Just now';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes} min ago';
    } else if (diff.inHours < 24) {
      return '${diff.inHours} hours ago';
    } else {
      return '${time.day}/${time.month} ${time.hour}:${time.minute.toString().padLeft(2, '0')}';
    }
  }

  Future<bool?> _showLogoutConfirmation(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF16213E),
        title: const Text(
          'Logout',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Are you sure you want to logout? Tracking will be stopped.',
          style: TextStyle(color: Colors.grey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('LOGOUT'),
          ),
        ],
      ),
    );
  }
}
