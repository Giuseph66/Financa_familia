import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum LaunchAction { speak, photo, type, statement, image }

/// Pedido vindo de fora do app: widget, atalho do ícone ou "compartilhar".
class LaunchRequest {
  const LaunchRequest(this.action, {this.name = '', this.bytes});

  final LaunchAction action;
  final String name;

  /// Conteúdo compartilhado. Nulo se o Android não deixou ler.
  final Uint8List? bytes;
}

/// Conversa com a MainActivity. Fora do Android não há nada para receber.
abstract final class LaunchActions {
  static const _channel = MethodChannel('financa/launch');

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Chama [onChanged] quando chega um pedido com o app já aberto.
  static void listen(VoidCallback? onChanged) {
    if (!_supported) return;
    _channel.setMethodCallHandler(
      onChanged == null
          ? null
          : (call) async {
              if (call.method == 'changed') onChanged();
            },
    );
  }

  /// Retira o pedido pendente. O mesmo pedido nunca volta duas vezes.
  static Future<LaunchRequest?> take() async {
    if (!_supported) return null;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('take');
      final action = LaunchAction.values
          .where((item) => item.name == map?['action'])
          .firstOrNull;
      if (map == null || action == null) return null;
      return LaunchRequest(
        action,
        name: map['name'] as String? ?? '',
        bytes: map['bytes'] as Uint8List?,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Pede ao Android para pôr o widget na tela inicial. Falso quando a tela
  /// inicial do celular não aceita o pedido.
  static Future<bool> pinWidget() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('pinWidget') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
