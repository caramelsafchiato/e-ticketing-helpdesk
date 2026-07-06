import 'package:flutter/material.dart';

class HelpdeskActions extends StatelessWidget {
  final Function(String, String) onUpdate; // status dan note

  const HelpdeskActions({super.key, required this.onUpdate});

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 10, children: [
      ElevatedButton(onPressed: () => onUpdate('in_progress', 'Sedang dikerjakan'), child: const Text('Proses')),
      ElevatedButton(onPressed: () => onUpdate('closed', 'Selesai'), child: const Text('Selesai')),
    ]);
  }
}