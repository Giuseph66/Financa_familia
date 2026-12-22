import 'package:financa/design_system/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

final _format = NumberFormat.currency(
  locale: 'pt_BR',
  symbol: 'R\$',
  decimalDigits: 2,
);

String formatCents(int cents) => _format.format(cents / 100);

/// "Esconder valores" ligado para tudo que estiver abaixo.
class MoneyPrivacy extends InheritedWidget {
  const MoneyPrivacy({required this.hidden, required super.child, super.key});

  final bool hidden;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MoneyPrivacy>()?.hidden ??
      false;

  @override
  bool updateShouldNotify(MoneyPrivacy oldWidget) => hidden != oldWidget.hidden;
}

class MoneyText extends StatelessWidget {
  const MoneyText(
    this.cents, {
    super.key,
    this.style,
    this.color,
    this.showPlus = false,
  });

  final int cents;
  final TextStyle? style;
  final Color? color;

  /// Mostra "+" em valor positivo, para a entrada não depender só da cor.
  final bool showPlus;

  @override
  Widget build(BuildContext context) {
    final hidden = MoneyPrivacy.of(context);
    final text = hidden
        ? 'R\$ ••••'
        : '${showPlus && cents > 0 ? '+' : ''}${formatCents(cents)}';
    final base = style ?? Theme.of(context).textTheme.titleMedium;
    return Text(
      text,
      semanticsLabel: hidden ? 'Valor oculto' : null,
      maxLines: 1,
      softWrap: false,
      style: base?.copyWith(
        color: color ?? base.color ?? context.colors.ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
