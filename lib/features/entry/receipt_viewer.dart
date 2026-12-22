import 'dart:typed_data';

import 'package:financa/data/financa_store.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:flutter/material.dart';

Future<void> showReceipt(
  BuildContext context,
  FinancaStore store,
  String receiptId,
) {
  // Criado fora do builder: uma reconstrução não pode baixar a foto de novo.
  final future = store.loadReceipt(receiptId);
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Comprovante')),
        body: SafeArea(
          child: FutureBuilder<Uint8List>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: EmptyState(
                    icon: Icons.broken_image_outlined,
                    title: 'Não foi possível abrir o comprovante',
                    description: 'Confira sua internet e tente de novo.',
                  ),
                );
              }
              final bytes = snapshot.data;
              if (bytes == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return InteractiveViewer(
                maxScale: 5,
                child: Center(child: Image.memory(bytes)),
              );
            },
          ),
        ),
      ),
    ),
  );
}
