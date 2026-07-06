import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:project_uas/screens/ticket_detail_screen.dart';

class TicketListScreen extends StatelessWidget {
  final String status; // Filter status (open, in_progress, closed, all)
  
  const TicketListScreen({super.key, required this.status});

  Future<List<Map<String, dynamic>>> _fetchTickets() async {
    final supabase = Supabase.instance.client;
    final currentUser = supabase.auth.currentUser;

    if (currentUser == null) throw Exception('User tidak ditemukan');

    // 1. Ambil role user terlebih dahulu
    final profile = await supabase
        .from('profile')
        .select('role')
        .eq('id', currentUser.id)
        .single();
    
    final String role = profile['role'];

    // 2. Siapkan query dasar
    var query = supabase.from('tickets').select();

    // 3. Terapkan filter berdasarkan role (RBAC)
    if (role == 'helpdesk') {
      // Helpdesk hanya melihat tiket yang ditugaskan ke mereka
      query = query.eq('helpdesk_id', currentUser.id);
    } else if (role == 'user') {
      // User hanya melihat tiket milik mereka sendiri
      query = query.eq('user_id', currentUser.id);
    }
    // Jika role 'admin', query dibiarkan tanpa filter (lihat semua tiket)

    // 4. Tambahkan filter status jika status bukan 'all'
    if (status != 'all') {
      query = query.eq('status', status);
    }

    return await query.order('created_at', ascending: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Tiket: ${status.toUpperCase()}'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _fetchTickets(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return const Center(child: Text('Tidak ada data tiket.'));
          }
          
          final tickets = snapshot.data!;
          
          return ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: tickets.length,
            itemBuilder: (context, index) {
              final ticket = tickets[index];
              return Card(
                elevation: 2,
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: _getStatusColor(ticket['status']),
                    child: const Icon(Icons.confirmation_number, color: Colors.white, size: 20),
                  ),
                  title: Text(
                    ticket['title'] ?? 'Tanpa Judul',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    ticket['description'] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TicketDetailScreen(ticket: ticket),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }

  // Helper untuk warna status agar lebih informatif
  Color _getStatusColor(String status) {
    switch (status) {
      case 'open': return Colors.orange;
      case 'in_progress': return Colors.purple;
      case 'closed': return Colors.green;
      default: return Colors.grey;
    }
  }
}