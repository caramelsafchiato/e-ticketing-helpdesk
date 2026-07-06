import 'package:flutter/material.dart';

class AdminActions extends StatelessWidget {
  final List<Map<String, dynamic>> helpdesks;
  final Function(String) onAssign;

  const AdminActions({super.key, required this.helpdesks, required this.onAssign});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      const Text('Tugaskan ke Helpdesk:'),
      DropdownButton<String>(
        hint: const Text('Pilih Helpdesk'),
        items: helpdesks
            .map((h) => DropdownMenuItem<String>(
                  value: h['id'] as String,
                  child: Text(h['full_name'] as String),
                ))
            .toList(),
        onChanged: (val) => onAssign(val!),
      ),
    ]);
  }
}