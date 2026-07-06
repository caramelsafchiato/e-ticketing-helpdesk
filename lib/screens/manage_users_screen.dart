import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ManageUsersScreen extends StatefulWidget {
  const ManageUsersScreen({super.key});

  @override
  State<ManageUsersScreen> createState() => _ManageUsersScreenState();
}

class _ManageUsersScreenState extends State<ManageUsersScreen> {
  List<Map<String, dynamic>> _users = [];
  bool _isLoading = true;

  // Daftar role yang valid dan sesuai dengan DropdownMenuItem
  final List<String> _validRoles = ['admin', 'helpdesk', 'user'];

  // Controllers untuk input tambah pengguna
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchUsers();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // Mengambil data semua pengguna dari tabel profile
  Future<void> _fetchUsers() async {
    setState(() => _isLoading = true);
    try {
      final response = await Supabase.instance.client
          .from('profile')
          .select('id, full_name, role')
          .order('full_name', ascending: true);
      
      setState(() {
        _users = List<Map<String, dynamic>>.from(response);
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error fetching users: $e');
      setState(() => _isLoading = false);
    }
  }

  // Fungsi untuk mengubah hak akses (role) pengguna
  Future<void> _updateRole(String userId, String newRole) async {
    showDialog(
      context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      await Supabase.instance.client
          .from('profile')
          .update({'role': newRole})
          .eq('id', userId);
          
      if (mounted) {
        Navigator.pop(context); // Tutup loading
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hak akses berhasil diperbarui!'), backgroundColor: Colors.green),
        );
        _fetchUsers(); // Segarkan data tabel
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memperbarui hak akses: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // Menampilkan Dialog Form Tambah Pengguna
  void _showAddUserDialog() {
    _nameController.clear();
    _emailController.clear();
    _passwordController.clear();
    String selectedRole = 'helpdesk'; // Default awal
    bool isSubmitting = false;

    showDialog(
      context: context,
      barrierDismissible: false, // Tidak bisa ditutup dengan klik luar
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Tambah Pengguna Baru', style: TextStyle(fontWeight: FontWeight.bold)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: _nameController,
                      decoration: const InputDecoration(labelText: 'Nama Lengkap', prefixIcon: Icon(Icons.person)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock)),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: selectedRole,
                      decoration: const InputDecoration(labelText: 'Role Akses', prefixIcon: Icon(Icons.admin_panel_settings)),
                      items: _validRoles.map((role) {
                        return DropdownMenuItem<String>(
                          value: role,
                          child: Text(role.toUpperCase()),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => selectedRole = val);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting ? null : () => Navigator.pop(context),
                  child: const Text('Batal', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade700, foregroundColor: Colors.white),
                  onPressed: isSubmitting ? null : () async {
                    final name = _nameController.text.trim();
                    final email = _emailController.text.trim();
                    final pass = _passwordController.text.trim();

                    if (name.isEmpty || email.isEmpty || pass.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Semua kolom harus diisi!'), backgroundColor: Colors.red),
                      );
                      return;
                    }

                    setDialogState(() => isSubmitting = true);
                    
                    try {
                      final supabase = Supabase.instance.client;
                      // Mendaftarkan akun di auth Supabase
                      final res = await supabase.auth.signUp(email: email, password: pass);
                      
                      if (res.user != null) {
                        // Memasukkan/Update data di tabel profile
                        await supabase.from('profile').upsert({
                          'id': res.user!.id,
                          'full_name': name,
                          'role': selectedRole,
                        });
                      }

                      if (mounted) {
                        Navigator.pop(context); // Tutup dialog
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Pengguna baru berhasil ditambahkan!'), backgroundColor: Colors.green),
                        );
                        _fetchUsers(); // Segarkan ulang list pengguna
                      }
                    } catch (e) {
                      setDialogState(() => isSubmitting = false);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Gagal menambah pengguna: $e'), backgroundColor: Colors.red),
                        );
                      }
                    }
                  },
                  child: isSubmitting 
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Text('Simpan'),
                ),
              ],
            );
          }
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kelola Pengguna', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: _isLoading 
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _users.length,
              itemBuilder: (context, index) {
                final user = _users[index];
                
                final rawRole = (user['role']?.toString().trim().toLowerCase()) ?? 'user';
                final currentRole = _validRoles.contains(rawRole) ? rawRole : 'user';

                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.teal.shade100,
                      child: Icon(Icons.person, color: Colors.teal.shade800),
                    ),
                    title: Text(
                      user['full_name'] ?? 'Tanpa Nama', 
                      style: const TextStyle(fontWeight: FontWeight.bold)
                    ),
                    subtitle: Text('Role aktif: ${currentRole.toUpperCase()}'),
                    
                    trailing: DropdownButton<String>(
                      value: currentRole,
                      underline: const SizedBox(),
                      icon: const Icon(Icons.arrow_drop_down_circle, color: Colors.teal),
                      items: _validRoles.map((String role) {
                        return DropdownMenuItem<String>(
                          value: role,
                          child: Text(role.toUpperCase(), style: const TextStyle(fontSize: 13)),
                        );
                      }).toList(),
                      onChanged: (newRole) {
                        if (newRole != null && newRole != currentRole) {
                          _updateRole(user['id'], newRole);
                        }
                      },
                    ),
                  ),
                );
              }
            ),
            
      // TOMBOL TAMBAH PENGGUNA DI SINI
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddUserDialog,
        icon: const Icon(Icons.person_add),
        label: const Text('Tambah Pengguna', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.teal.shade700,
        foregroundColor: Colors.white,
      ),
    );
  }
}