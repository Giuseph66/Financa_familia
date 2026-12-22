import 'dart:ui';

import 'package:financa/design_system/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// Duração que respeita "remover animações" do celular.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

/// Vidro: o conteúdo de trás passa desfocado e com a cor reforçada.
///
/// Só para o que flutua sobre a tela (barra e folhas). Lista e valor ficam em
/// fundo sólido, porque precisam ser lidos. Com alto contraste ligado, vira
/// superfície opaca.
class Glass extends StatelessWidget {
  const Glass({
    required this.child,
    required this.borderRadius,
    this.opacity = 0.72,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double opacity;

  /// Saturação de 1,6: sem ela o desfoque sobre fundo escuro vira cinza.
  static const _vivid = ColorFilter.matrix(<double>[
    1.4722, -0.4291, -0.0433, 0, 0, //
    -0.1278, 1.1709, -0.0433, 0, 0, //
    -0.1278, -0.4291, 1.5567, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final solid = MediaQuery.highContrastOf(context);
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceRaised.withValues(alpha: solid ? 1 : opacity),
        borderRadius: borderRadius,
      ),
      // A borda clara é o reflexo da quina do vidro. Vai por cima, para o
      // conteúdo não a cobrir.
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(
            color: solid
                ? colors.lineStrong
                : colors.ink.withValues(alpha: 0.12),
          ),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
    return ClipRRect(
      borderRadius: borderRadius,
      child: solid
          ? decorated
          : BackdropFilter(
              filter: ImageFilter.compose(
                outer: _vivid,
                inner: ImageFilter.blur(
                  sigmaX: 24,
                  sigmaY: 24,
                  tileMode: TileMode.mirror,
                ),
              ),
              child: decorated,
            ),
    );
  }
}

/// Cede um pouco sob o dedo e volta. Só efeito; o toque é do filho.
class Pressable extends StatefulWidget {
  const Pressable({required this.child, super.key});
  final Widget child;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  var _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? 0.96 : 1,
      duration: motion(context, _down ? 90 : 260),
      curve: Curves.easeOutCubic,
      child: widget.child,
    ),
  );
}

/// Troca de aba: a nova entra do lado para onde se foi, a antiga só apaga.
class SlideFadeSwitcher extends StatelessWidget {
  const SlideFadeSwitcher({
    required this.index,
    required this.forward,
    required this.child,
    super.key,
  });

  final int index;
  final bool forward;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motion(context, 260),
    reverseDuration: motion(context, 90),
    switchInCurve: Curves.easeOutCubic,
    layoutBuilder: (current, previous) => Stack(
      alignment: Alignment.topCenter,
      fit: StackFit.expand,
      children: [...previous, ?current],
    ),
    transitionBuilder: (child, animation) {
      final entering = child.key == ValueKey(index);
      return FadeTransition(
        opacity: animation,
        child: entering
            ? SlideTransition(
                position: Tween(
                  begin: Offset(forward ? 0.05 : -0.05, 0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              )
            : child,
      );
    },
    child: KeyedSubtree(key: ValueKey(index), child: child),
  );
}
