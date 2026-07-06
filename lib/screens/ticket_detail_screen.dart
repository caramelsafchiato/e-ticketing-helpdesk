import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TicketDetailScreen extends StatefulWidget {
  final Map<String, dynamic> ticket;
  const TicketDetailScreen({super.key, required this.ticket});

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  String? role;
  String? selectedHelpdeskId;
  List<Map<String, dynamic>> helpdeskList  = [];
  List<Map<String, dynamic>> historyList   = [];
  List<Map<String, dynamic>> commentList   = [];
  late Map<String, dynamic> currentTicket;
  bool isLoading    = true;
  String? errorMessage;

  // Controllers
  final TextEditingController _reportController  = TextEditingController();
  final TextEditingController _commentController = TextEditingController();

  // Upload
  File? _selectedImage;
  bool _isUploading = false;

  // Realtime
  RealtimeChannel? _ticketChannel;
  RealtimeChannel? _commentChannel;

  @override
  void initState() {
    super.initState();
    currentTicket = Map<String, dynamic>.from(widget.ticket);
    _loadInitialData();
  }

  @override
  void dispose() {
    _reportController.dispose();
    _commentController.dispose();
    _ticketChannel?.unsubscribe();
    _commentChannel?.unsubscribe();
    super.dispose();
  }

  // ── Format tanggal + jam ───────────────────────────────────────────
  String _formatDateTime(String? raw) {
    if (raw == null) return '-';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}/'
             '${dt.month.toString().padLeft(2, '0')}/'
             '${dt.year} '
             '${dt.hour.toString().padLeft(2, '0')}:'
             '${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.length >= 16 ? raw.substring(0, 16) : raw;
    }
  }

  Future<void> _loadInitialData() async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) {
      setState(() => isLoading = false);
      return;
    }

    try {
      final profile = await supabase
          .from('profile').select('role').eq('id', user.id).single();
      
      List<Map<String, dynamic>> helpdesks = [];
      if (profile['role'] == 'admin') {
        helpdesks = List<Map<String, dynamic>>.from(
          await supabase.from('profile').select('id, full_name').eq('role', 'helpdesk'),
        );
      }

      final ticketFresh = await supabase
          .from('tickets').select().eq('id', currentTicket['id']).single();
          
      // === LOGIKA BARU: AUTO-ASSIGN KETIKA ADMIN BUKA TIKET OPEN ===
      Map<String, dynamic> updatedTicket = Map.from(ticketFresh);
      if (profile['role'] == 'admin' && ticketFresh['status'] == 'open') {
        // 1. Update status di database
        await supabase.from('tickets').update({'status': 'assigned'}).eq('id', ticketFresh['id']);
        
        // 2. Tambahkan ke riwayat tracking
        await supabase.from('ticket_histories').insert({
          'ticket_id' : ticketFresh['id'],
          'changed_by': user.id,
          'old_status': 'open',
          'new_status': 'assigned',
          'note'      : 'Tiket telah diterima dan sedang ditinjau oleh Admin.',
        });
        
        // 3. Update variabel lokal agar UI langsung berubah
        updatedTicket['status'] = 'assigned';
      }
      // ==============================================================
      
      final history = await supabase
          .from('ticket_histories').select('*')
          .eq('ticket_id', currentTicket['id'])
          .order('created_at', ascending: false);
      
      // Menggunakan user_id untuk relasi profile (Komentar)
      final comments = await supabase
          .from('ticket_comments')
          .select('*, profile:user_id(full_name, role)') 
          .eq('ticket_id', currentTicket['id'])
          .order('created_at', ascending: true);
          
      setState(() {
        role         = profile['role'];
        helpdeskList = helpdesks;
        historyList  = List<Map<String, dynamic>>.from(history);
        commentList  = List<Map<String, dynamic>>.from(comments);
        currentTicket = updatedTicket; // Gunakan tiket yang sudah di-update
        isLoading    = false;
        errorMessage = null;
      });
      
      _subscribeRealtime();
    } catch (e) {
      debugPrint('Error loading detail: $e');
      setState(() {
        isLoading    = false;
        errorMessage = e.toString();
      });
    }
  }

  void _subscribeRealtime() {
    final supabase = Supabase.instance.client;
    final ticketId = currentTicket['id'].toString();

    // Subscribe perubahan status tiket
    _ticketChannel = supabase
        .channel('ticket-$ticketId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'tickets',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: ticketId,
          ),
          callback: (payload) {
            if (mounted) {
              setState(() {
                currentTicket = {...currentTicket, ...payload.newRecord};
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(Icons.notifications_active, color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Text('Status tiket diperbarui: ${_statusLabel(payload.newRecord['status'] ?? '')}'),
                    ],
                  ),
                  backgroundColor: Colors.blue.shade700,
                  duration: const Duration(seconds: 3),
                ),
              );
              _refreshHistory();
            }
          },
        )
        .subscribe();
        
    // Subscribe komentar baru
    _commentChannel = supabase
        .channel('comments-$ticketId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'ticket_comments',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'ticket_id',
            value: ticketId,
          ),
          callback: (payload) {
            if (mounted) _refreshComments();
          },
        )
        .subscribe();
  }

  Future<void> _refreshHistory() async {
    final supabase = Supabase.instance.client;
    try {
      final history = await supabase
          .from('ticket_histories').select('*')
          .eq('ticket_id', currentTicket['id'])
          .order('created_at', ascending: false);
          
      final ticketFresh = await supabase
          .from('tickets').select().eq('id', currentTicket['id']).single();
          
      setState(() {
        historyList   = List<Map<String, dynamic>>.from(history);
        currentTicket = ticketFresh;
      });
    } catch (e) {
      debugPrint('Error refreshing history: $e');
    }
  }

  Future<void> _refreshComments() async {
    final supabase = Supabase.instance.client;
    try {
      final comments = await supabase
          .from('ticket_comments')
          .select('*, profile:user_id(full_name, role)')
          .eq('ticket_id', currentTicket['id'])
          .order('created_at', ascending: true);
          
      setState(() {
        commentList = List<Map<String, dynamic>>.from(comments);
      });
    } catch (e) {
      debugPrint('Error refreshing comments: $e');
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: source, imageQuality: 70);
    if (picked != null) {
      setState(() => _selectedImage = File(picked.path));
    }
  }

  void _showImageSourceDialog() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Colors.blue),
                title: const Text('Ambil dari Kamera'),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library, color: Colors.purple),
                title: const Text('Pilih dari Galeri'),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.gallery);
                },
              ),
              if (_selectedImage != null)
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text('Hapus Lampiran'),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _selectedImage = null);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _uploadImage(String ticketId) async {
    if (_selectedImage == null) return null;
    try {
      final supabase  = Supabase.instance.client;
      final fileName  = '${ticketId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final filePath  = 'ticket-attachments/$fileName';

      await supabase.storage.from('attachments').upload(
        filePath,
        _selectedImage!,
        fileOptions: const FileOptions(contentType: 'image/jpeg'),
      );
      final publicUrl = supabase.storage.from('attachments').getPublicUrl(filePath);
      return publicUrl;
    } catch (e) {
      debugPrint('Upload error: $e');
      return null;
    }
  }

  Future<void> _assignHelpdesk() async {
    if (selectedHelpdeskId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih helpdesk terlebih dahulu!')),
      );
      return;
    }

    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final ticketId  = currentTicket['id'];
      final oldStatus = currentTicket['status'];
      if (ticketId == null) throw Exception('ID tiket tidak ditemukan.');

      final updateResponse = await supabase
          .from('tickets')
          .update({'helpdesk_id': selectedHelpdeskId, 'status': 'in_progress'})
          .eq('id', ticketId).select().maybeSingle();
          
      if (updateResponse == null) {
        throw Exception('Update tiket gagal. Periksa RLS policy di Supabase.');
      }

      await supabase.from('ticket_histories').insert({
        'ticket_id' : ticketId,
        'changed_by': user.id,
        'old_status': oldStatus,
        'new_status': 'in_progress',
        'note'      : 'Tiket ditugaskan ke helpdesk oleh Admin.',
      });
      
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tiket berhasil ditugaskan! Status → In Progress.'),
            backgroundColor: Colors.green,
          ),
        );
        await _refreshHistory();
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: ${e.toString()}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _submitReport() async {
    final note = _reportController.text.trim();
    if (note.isEmpty && _selectedImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi laporan atau lampirkan gambar terlebih dahulu!')),
      );
      return;
    }

    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;
    
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      setState(() => _isUploading = true);
      final currentStatus = currentTicket['status'];
      String? imageUrl;
      
      if (_selectedImage != null) {
        imageUrl = await _uploadImage(currentTicket['id'].toString());
      }

      final noteText = [
        if (note.isNotEmpty) note,
        if (imageUrl != null) '[Lampiran: $imageUrl]',
      ].join('\n');
      
      await supabase.from('ticket_histories').insert({
        'ticket_id' : currentTicket['id'],
        'changed_by': user.id,
        'old_status': currentStatus,
        'new_status': currentStatus,
        'note'      : noteText,
      });
      
      _reportController.clear();
      setState(() {
        _selectedImage = null;
        _isUploading   = false;
      });
      
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Laporan berhasil dikirim!'), backgroundColor: Colors.green),
        );
        await _refreshHistory();
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      setState(() => _isUploading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: ${e.toString()}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _closeTicket() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Selesaikan Tiket'),
        content: const Text('Apakah kamu yakin pekerjaan sudah selesai?\nStatus tiket akan berubah menjadi Closed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Selesai', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;
    
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final oldStatus = currentTicket['status'];
      final ticketId  = currentTicket['id'];
      
      final updateResult = await supabase
          .from('tickets').update({'status': 'closed'})
          .eq('id', ticketId).select().maybeSingle();
          
      if (updateResult == null) {
        throw Exception('Gagal update status. Periksa RLS policy helpdesk UPDATE.');
      }

      await supabase.from('ticket_histories').insert({
        'ticket_id' : ticketId,
        'changed_by': user.id,
        'old_status': oldStatus,
        'new_status': 'closed',
        'note'      : 'Pekerjaan selesai. Tiket ditutup oleh Helpdesk.',
      });
      
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tiket berhasil diselesaikan!'), backgroundColor: Colors.green),
        );
        await _refreshHistory();
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: ${e.toString()}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _sendComment() async {
    final message = _commentController.text.trim();
    if (message.isEmpty) return;

    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;
    
    try {
      await supabase.from('ticket_comments').insert({
        'ticket_id': currentTicket['id'],
        'user_id'  : user.id, 
        'message'  : message,
      });
      
      _commentController.clear();
      await _refreshComments();
    } catch (e) {
      debugPrint('Error send comment: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengirim komentar: ${e.toString()}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'open':        return Colors.orange;
      case 'assigned':    return Colors.indigo;
      case 'in_progress': return Colors.purple;
      case 'closed':      return Colors.green;
      default:            return Colors.grey;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'open':        return 'OPEN';
      case 'assigned':    return 'ASSIGNED';
      case 'in_progress': return 'IN PROGRESS';
      case 'closed':      return 'CLOSED';
      default:            return status.toUpperCase();
    }
  }

  Color _roleColor(String role) {
    switch (role) {
      case 'admin':    return Colors.red;
      case 'helpdesk': return Colors.purple;
      default:         return Colors.blue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = currentTicket['status'] ?? '';
    
    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Tiket', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () async {
                await _refreshHistory();
                await _refreshComments();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    // ── Info Tiket ───────────────────────────────────
                    Text(currentTicket['title'] ?? '-',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    
                    if (currentTicket['description'] != null) ...[
                      Text(currentTicket['description'],
                          style: TextStyle(color: Colors.grey.shade700, fontSize: 14)),
                      const SizedBox(height: 12),
                    ],

                    // Badge status
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: _statusColor(status).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _statusLabel(status),
                        style: TextStyle(
                          color: _statusColor(status),
                          fontWeight: FontWeight.bold, fontSize: 12,
                        ),
                      ),
                    ),
                    
                    // Menampilkan Foto Lampiran User
                    if (currentTicket['attachment_url'] != null && currentTicket['attachment_url'].toString().isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('Lampiran dari Pengguna:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          currentTicket['attachment_url'],
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            padding: const EdgeInsets.all(16),
                            color: Colors.grey.shade200,
                            child: const Center(
                              child: Column(
                                children: [
                                  Icon(Icons.broken_image, color: Colors.grey, size: 30),
                                  Text('Gagal memuat gambar', style: TextStyle(color: Colors.grey)),
                                ],
                              )
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50, borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text('Error: $errorMessage',
                            style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
                      ),
                    ],

                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 8),

                    // ── PANEL ADMIN ──────────────────────────────────
                    // Panel muncul untuk status open ATAU assigned
                    if (role == 'admin' && (status == 'open' || status == 'assigned')) ...[
                      const Text('Tugaskan ke Helpdesk',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(10), color: Colors.white,
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            hint: const Text('Pilih Helpdesk'),
                            value: selectedHelpdeskId,
                            items: helpdeskList.map((h) => DropdownMenuItem<String>(
                              value: h['id'] as String, child: Text(h['full_name']),
                            )).toList(),
                            onChanged: (val) => setState(() => selectedHelpdeskId = val),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            backgroundColor: Colors.blue.shade700, foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.assignment_ind),
                          label: const Text('Tugaskan ke Helpdesk',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: _assignHelpdesk,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 8),
                    ],

                    // Info panel admin untuk status in_progress dan closed
                    if (role == 'admin' && status != 'open' && status != 'assigned') ...[
                      Container(
                        width: double.infinity, padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: status == 'closed' ? Colors.green.shade50 : Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: status == 'closed' ? Colors.green.shade100 : Colors.blue.shade100,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              status == 'closed' ? Icons.check_circle : Icons.info_outline,
                              color: status == 'closed' ? Colors.green.shade700 : Colors.blue.shade700,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              status == 'closed'
                                  ? 'Tiket sudah selesai dan ditutup.'
                                  : 'Tiket sedang diproses oleh Helpdesk.',
                              style: TextStyle(
                                color: status == 'closed' ? Colors.green.shade700 : Colors.blue.shade700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 8),
                    ],

                    // ── PANEL HELPDESK: Laporan + Upload ─────────────
                    if (role == 'helpdesk' && status != 'closed') ...[
                      const Text('Buat Laporan',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _reportController, maxLines: 3,
                        decoration: InputDecoration(
                          hintText: 'Tulis laporan penanganan tiket...',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.all(12),
                        ),
                      ),
                      const SizedBox(height: 8),

                      if (_selectedImage != null) ...[
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(_selectedImage!, height: 150, width: double.infinity, fit: BoxFit.cover),
                            ),
                            Positioned(
                              top: 4, right: 4,
                              child: GestureDetector(
                                onTap: () => setState(() => _selectedImage = null),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                                  child: const Icon(Icons.close, color: Colors.white, size: 16),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],

                      // Tombol lampiran
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.blue.shade700,
                          side: BorderSide(color: Colors.blue.shade200),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.attach_file, size: 18),
                        label: Text(_selectedImage == null ? 'Tambah Lampiran (Foto/Kamera)' : 'Ganti Lampiran'),
                        onPressed: _showImageSourceDialog,
                      ),
                      const SizedBox(height: 10),

                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                backgroundColor: Colors.purple.shade700, foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: _isUploading
                                  ? const SizedBox(width: 16, height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                  : const Icon(Icons.send),
                              label: const Text('Kirim Laporan',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: _isUploading ? null : _submitReport,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                backgroundColor: Colors.green.shade700, foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: const Icon(Icons.check_circle),
                              label: const Text('Selesai',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: _closeTicket,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 8),
                    ],

                    if (role == 'helpdesk' && status == 'closed') ...[
                      Container(
                        width: double.infinity, padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50, borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.green.shade100),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle, color: Colors.green.shade700, size: 18),
                            const SizedBox(width: 8),
                            Text('Tiket sudah selesai dan ditutup.',
                                style: TextStyle(color: Colors.green.shade700, fontSize: 13)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 8),
                    ],

                    // ── Tracking Riwayat ─────────────────────────────
                    const Text('Tracking Riwayat',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 12),

                    historyList.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Column(
                                children: [
                                  Icon(Icons.history, color: Colors.grey.shade400, size: 40),
                                  const SizedBox(height: 8),
                                  Text('Belum ada riwayat.',
                                      style: TextStyle(color: Colors.grey.shade500)),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: historyList.length,
                            itemBuilder: (context, index) {
                              final h      = historyList[index];
                              final newSt  = h['new_status']?.toString() ?? '-';
                              final oldSt  = h['old_status']?.toString() ?? '-';
                              final note   = h['note']?.toString();
                              final isImage = note != null && note.contains('[Lampiran:');

                              String? imageUrl;
                              String? displayNote = note;
                              if (isImage && note != null) {
                                final match = RegExp(r'\[Lampiran: (.+?)\]').firstMatch(note);
                                imageUrl = match?.group(1);
                                displayNote = note.replaceAll(RegExp(r'\[Lampiran: .+?\]'), '').trim();
                              }

                              return Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white, borderRadius: BorderRadius.circular(10),
                                  boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.08),
                                      blurRadius: 6, offset: const Offset(0, 2))],
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.only(top: 4, right: 10),
                                      width: 10, height: 10,
                                      decoration: BoxDecoration(
                                        color: _statusColor(newSt), shape: BoxShape.circle,
                                      ),
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(_statusLabel(newSt),
                                              style: TextStyle(fontWeight: FontWeight.bold,
                                                  color: _statusColor(newSt), fontSize: 12)),
                                          const SizedBox(height: 2),
                                          Text('${_statusLabel(oldSt)} → ${_statusLabel(newSt)}',
                                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                          if (displayNote != null && displayNote.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Container(
                                              width: double.infinity,
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(
                                                color: Colors.grey.shade50,
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: Colors.grey.shade200),
                                              ),
                                              child: Text(displayNote,
                                                  style: const TextStyle(fontSize: 13)),
                                            ),
                                          ],
                                          if (imageUrl != null) ...[
                                            const SizedBox(height: 6),
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(8),
                                              child: Image.network(imageUrl, height: 150,
                                                  width: double.infinity, fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) =>
                                                  const Icon(Icons.broken_image, color: Colors.grey)),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(_formatDateTime(h['created_at']?.toString()),
                                        style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                                        textAlign: TextAlign.right),
                                  ],
                                ),
                              );
                            },
                          ),

                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 8),

                    // ── Komentar / Reply (semua role) ────────
                    const Text('Komentar',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 12),

                    commentList.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text('Belum ada komentar.',
                                  style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                            ),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: commentList.length,
                            itemBuilder: (context, index) {
                              final c          = commentList[index];
                              final senderName = c['profile']?['full_name'] ?? 'Pengguna';
                              final senderRole = c['profile']?['role'] ?? 'user';
                              
                              final isMe       = c['user_id'] == Supabase.instance.client.auth.currentUser?.id;
                              
                              return Align(
                                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(10),
                                  constraints: BoxConstraints(
                                    maxWidth: MediaQuery.of(context).size.width * 0.75,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isMe ? Colors.blue.shade600 : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: isMe
                                        ? CrossAxisAlignment.end
                                        : CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(senderName,
                                              style: TextStyle(
                                                fontSize: 11, fontWeight: FontWeight.bold,
                                                color: isMe ? Colors.white70 : Colors.black87,
                                              )),
                                          const SizedBox(width: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: _roleColor(senderRole).withOpacity(0.2),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Text(senderRole.toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 9, fontWeight: FontWeight.bold,
                                                  color: _roleColor(senderRole),
                                                )),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(c['message'] ?? '',
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: isMe ? Colors.white : Colors.black87,
                                          )),
                                      const SizedBox(height: 4),
                                      Text(_formatDateTime(c['created_at']?.toString()),
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: isMe ? Colors.white60 : Colors.grey.shade500,
                                          )),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),

                    const SizedBox(height: 12),

                    // Input komentar
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _commentController,
                            decoration: InputDecoration(
                              hintText: 'Tulis komentar...',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              isDense: true,
                            ),
                            onSubmitted: (_) => _sendComment(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CircleAvatar(
                          backgroundColor: Colors.blue.shade700,
                          child: IconButton(
                            icon: const Icon(Icons.send, color: Colors.white, size: 18),
                            onPressed: _sendComment,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }
}