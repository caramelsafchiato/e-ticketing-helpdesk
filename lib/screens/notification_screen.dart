import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:project_uas/screens/ticket_detail_screen.dart';

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  List<Map<String, dynamic>> _notifications = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;

    try {
      // 1. Cek role user
      final profile = await supabase.from('profile').select('role').eq('id', user.id).single();
      final role = profile['role'] ?? 'user';

      // 2. Ambil ID tiket yang relevan dengan user tersebut
      List<dynamic> myTickets = [];
      if (role == 'admin') {
        myTickets = await supabase.from('tickets').select('id');
      } else if (role == 'helpdesk') {
        myTickets = await supabase.from('tickets').select('id').eq('helpdesk_id', user.id);
      } else {
        myTickets = await supabase.from('tickets').select('id').eq('user_id', user.id);
      }

      if (myTickets.isEmpty) {
        setState(() => _isLoading = false);
        return;
      }

      final ticketIds = myTickets.map((t) => t['id']).toList();

      // 3. Ambil riwayat dari tiket-tiket tersebut sebagai Notifikasi
      final histories = await supabase
          .from('ticket_histories')
          .select('*, tickets(title, description, status)')
          .inFilter('ticket_id', ticketIds)
          .order('created_at', ascending: false);

      setState(() {
        _notifications = List<Map<String, dynamic>>.from(histories);
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error fetching notifications: $e');
      setState(() => _isLoading = false);
    }
  }
  
  // Format waktu sederhana
  String _timeAgo(String? timestamp) {
    if (timestamp == null) return '';
    final dt = DateTime.parse(timestamp).toLocal();
    final diff = DateTime.now().difference(dt);
    if (diff.inDays > 0) return '${diff.inDays} hari yang lalu';
    if (diff.inHours > 0) return '${diff.inHours} jam yang lalu';
    if (diff.inMinutes > 0) return '${diff.inMinutes} menit yang lalu';
    return 'Baru saja';
  }

  // Mengambil full data tiket sebelum navigasi
  Future<void> _goToDetail(int ticketId) async {
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final ticketData = await Supabase.instance.client
          .from('tickets').select().eq('id', ticketId).single();
      if (mounted) {
        Navigator.pop(context); // tutup loading
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => TicketDetailScreen(ticket: ticketData)),
        );
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      debugPrint('Error navigasi tiket: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifikasi', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _notifications.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.notifications_off_outlined, size: 64, color: Colors.grey.shade400),
                      const SizedBox(height: 16),
                      Text('Belum ada notifikasi', style: TextStyle(color: Colors.grey.shade600, fontSize: 16)),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: _notifications.length,
                  separatorBuilder: (context, index) => Divider(height: 1, color: Colors.grey.shade200),
                  itemBuilder: (context, index) {
                    final notif = _notifications[index];
                    final ticketInfo = notif['tickets'] ?? {};
                    final title = ticketInfo['title'] ?? 'Tiket #${notif['ticket_id']}';
                    final newStatus = notif['new_status']?.toString().toUpperCase() ?? '';
                    
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(
                        backgroundColor: Colors.amber.shade100,
                        child: Icon(Icons.notifications_active, color: Colors.amber.shade700, size: 20),
                      ),
                      title: Text(
                        'Pembaruan Tiket: $title',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text('Status berubah menjadi $newStatus', style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 4),
                          Text(_timeAgo(notif['created_at']), style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                      onTap: () => _goToDetail(notif['ticket_id']),
                    );
                  },
                ),
    );
  }
}