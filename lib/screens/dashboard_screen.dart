import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:project_uas/screens/profile_screen.dart';
import 'package:project_uas/screens/ticket_list_screen.dart';
import 'package:project_uas/screens/add_ticket_screen.dart';
import 'package:project_uas/screens/manage_users_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Future<Map<String, dynamic>>? _dashboardFuture;

  @override
  void initState() {
    super.initState();
    _dashboardFuture = _fetchDashboardData();
  }

  void _refresh() {
    setState(() {
      _dashboardFuture = _fetchDashboardData();
    });
  }

  Future<Map<String, dynamic>> _fetchDashboardData() async {
    final supabase = Supabase.instance.client;
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) throw Exception('Not logged in');

    try {
      final profile = await supabase
          .from('profile')
          .select()
          .eq('id', currentUser.id)
          .single();
      final role = profile['role'] ?? 'user';

      List<dynamic> tickets = [];
      if (role == 'admin') {
        tickets = await supabase.from('tickets').select();
      } else if (role == 'helpdesk') {
        tickets = await supabase
            .from('tickets')
            .select()
            .eq('helpdesk_id', currentUser.id);
      } else {
        tickets = await supabase
            .from('tickets')
            .select()
            .eq('user_id', currentUser.id);
      }

      // ── LOGIKA PENGHITUNGAN 5 STATISTIK ──
      final int open       = tickets.where((t) => t['status'] == 'open').length;
      final int assigned   = tickets.where((t) => t['status'] == 'assigned').length; 
      final int inProgress = tickets.where((t) => t['status'] == 'in_progress').length;
      final int closed     = tickets.where((t) => t['status'] == 'closed').length;
      
      return {
        'full_name'  : profile['full_name'] ?? 'Pengguna',
        'role'       : role,
        'total'      : tickets.length,
        'open'       : open,
        'assigned'   : assigned, 
        'in_progress': inProgress,
        'closed'     : closed,
      };
    } catch (e) {
      debugPrint('Error: $e');
      rethrow;
    }
  }

  void _goToTickets(String status) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TicketListScreen(status: status)),
    ).then((_) => _refresh());
  }

  @override
  Widget build(BuildContext context) {
    // ── Deteksi apakah mode gelap sedang aktif ──
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
          IconButton(
            icon: const Icon(Icons.account_circle, size: 30),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfileScreen()),
            ).then((_) => _refresh()),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _dashboardFuture ?? _fetchDashboardData(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 48),
                  const SizedBox(height: 12),
                  const Text('Gagal memuat dashboard.'),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: _refresh,
                    child: const Text('Coba Lagi'),
                  ),
                ],
              ),
            );
          }

          final data = snapshot.data!;
          final role = data['role'].toString();
          
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Dashboard ${role.toUpperCase()}',
                    style: TextStyle(
                      // Sesuaikan warna teks berdasarkan tema
                      color: isDark ? Colors.blue.shade300 : Colors.blue.shade800,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    'Selamat datang, ${data['full_name']}!',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 24),

                  // ── GRID STATISTIK TIKET (5 ITEM) ──
                  Expanded(
                    child: GridView.count(
                      crossAxisCount: 2,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                      childAspectRatio: 1.2,
                      children: [
                        _buildGridBox(
                          'Total',
                          data['total'].toString(),
                          Icons.confirmation_number,
                          Colors.blue,
                          () => _goToTickets('all'),
                        ),
                        _buildGridBox(
                          'Open',
                          data['open'].toString(),
                          Icons.assignment_late,
                          Colors.orange,
                          () => _goToTickets('open'),
                        ),
                        _buildGridBox(
                          'Assign',
                          data['assigned'].toString(),
                          Icons.assignment_ind,
                          Colors.indigo,
                          () => _goToTickets('assigned'),
                        ),
                        _buildGridBox(
                          'In Progress',
                          data['in_progress'].toString(),
                          Icons.autorenew,
                          Colors.purple,
                          () => _goToTickets('in_progress'),
                        ),
                        _buildGridBox(
                          'Closed',
                          data['closed'].toString(),
                          Icons.check_circle,
                          Colors.green,
                          () => _goToTickets('closed'),
                        ),
                      ],
                    ),
                  ),

                  _buildActionButtons(role),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildGridBox(
    String title,
    String count,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          // Sesuaikan warna background kotak agar gelap di Dark Mode
          color: isDark ? Colors.grey.shade900 : Colors.white,
          borderRadius: BorderRadius.circular(16),
          // Hilangkan bayangan di mode gelap agar lebih bersih
          boxShadow: isDark 
              ? [] 
              : [
                  BoxShadow(
                    color: Colors.grey.withAlpha((0.1 * 255).round()),
                    blurRadius: 8,
                  ),
                ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const Spacer(),
            Text(
              count,
              style: TextStyle(
                fontSize: 28, 
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            Text(
              title,
              style: TextStyle(
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600, 
                fontSize: 14
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(String role) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        if (role == 'admin') ...[
          _buildButton(
            'Tambah Tiket',
            Icons.add,
            isDark ? Colors.blue.shade900.withOpacity(0.4) : Colors.blue.shade50,
            isDark ? Colors.blue.shade200 : Colors.blue.shade900,
            () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AddTicketScreen()),
            ).then((_) => _refresh()),
          ),
          const SizedBox(height: 12),
          _buildButton(
            'Kelola Semua Tiket',
            Icons.admin_panel_settings,
            isDark ? Colors.grey.shade800 : Colors.grey.shade50,
            isDark ? Colors.white : Colors.black87,
            () => _goToTickets('all'),
          ),
          const SizedBox(height: 12),
          _buildButton(
            'Kelola Pengguna',
            Icons.manage_accounts,
            isDark ? Colors.teal.shade900.withOpacity(0.4) : Colors.teal.shade50,
            isDark ? Colors.teal.shade200 : Colors.teal.shade900,
            () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ManageUsersScreen()),
            ).then((_) => _refresh()),
          ),
        ] else if (role == 'helpdesk') ...[
          _buildButton(
            'Tugas Tiket',
            Icons.assignment_ind,
            isDark ? Colors.purple.shade900.withOpacity(0.4) : Colors.purple.shade50,
            isDark ? Colors.purple.shade200 : Colors.purple.shade900,
            () => _goToTickets('all'),
          ),
        ] else ...[
          _buildButton(
            'Buat Tiket',
            Icons.add,
            isDark ? Colors.blue.shade900.withOpacity(0.4) : Colors.blue.shade50,
            isDark ? Colors.blue.shade200 : Colors.blue.shade900,
            () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AddTicketScreen()),
            ).then((_) => _refresh()),
          ),
        ],
      ],
    );
  }

  Widget _buildButton(
    String label,
    IconData icon,
    Color bg,
    Color fg,
    VoidCallback onPressed,
  ) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          backgroundColor: bg,
          foregroundColor: fg,
        ),
        icon: Icon(icon),
        label: Text(label),
        onPressed: onPressed,
      ),
    );
  }
}