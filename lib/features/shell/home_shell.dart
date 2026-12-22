import 'dart:async';

import 'package:financa/core/launch/launch_actions.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/glass.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/radii.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/auth/auth_service.dart';
import 'package:financa/features/capture/capture_reader.dart';
import 'package:financa/features/capture/capture_sheet.dart';
import 'package:financa/features/entry/entry_sheet.dart';
import 'package:financa/features/home/home_tab.dart';
import 'package:financa/features/house/house_tab.dart';
import 'package:financa/features/reports/reports_tab.dart';
import 'package:financa/features/statement/import_screen.dart';
import 'package:financa/features/transactions/transactions_tab.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Moldura do app depois do login: dados da Casa, abas e entrada rápida.
class HomeShell extends StatefulWidget {
  const HomeShell({
    required this.uid,
    required this.displayName,
    this.store,
    super.key,
  });

  final String uid;
  final String displayName;

  /// Só para testes; no app a moldura cria o seu.
  @visibleForTesting
  final FinancaStore? store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final FinancaStore _store =
      widget.store ??
      FinancaStore(uid: widget.uid, displayName: widget.displayName);
  late final StreamSubscription<String> _errors;

  var _tab = 0;
  var _forward = true;
  var _capturing = false;
  var _launchChecked = false;
  var _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _memberId;
  var _hidden = false;

  @override
  void initState() {
    super.initState();
    _errors = _store.writeErrors.listen((message) {
      if (mounted) showMessage(context, message);
    });
    _store.addListener(_onStore);
    LaunchActions.listen(_takeLaunch);
    unawaited(_store.start());
    _onStore();
    unawaited(_recoverPhoto());
  }

  @override
  void dispose() {
    LaunchActions.listen(null);
    _store.removeListener(_onStore);
    unawaited(_errors.cancel());
    _store.dispose();
    super.dispose();
  }

  /// O Android pode fechar o app enquanto a câmera está aberta. A foto fica
  /// guardada e é retomada aqui, quando os dados terminam de carregar.
  Future<void> _recoverPhoto() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final lost = await ImagePicker().retrieveLostData();
      final bytes = await lost.files?.firstOrNull?.readAsBytes();
      if (bytes == null || !mounted) return;
      while (mounted && !_store.ready) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      if (mounted) await _capture(CaptureMedia.photo(bytes));
    } catch (_) {
      // Sem foto para recuperar.
    }
  }

  void _goTo(int index) => setState(() {
    _forward = index > _tab;
    _tab = index;
  });

  /// Widget, atalho ou arquivo compartilhado. Espera a Casa carregar, porque
  /// tudo aqui precisa de contas e categorias.
  Future<void> _takeLaunch() async {
    if (!mounted || !_store.ready) return;
    final request = await LaunchActions.take();
    if (request == null || !mounted) return;
    if (!_store.canWrite) {
      showMessage(context, 'Seu acesso nesta Casa é só de leitura.');
      return;
    }
    final bytes = request.bytes;
    switch (request.action) {
      case LaunchAction.speak:
        await _capture(null);
      case LaunchAction.photo:
        final photo = await pickReceiptPhoto(
          context,
          source: ImageSource.camera,
        );
        if (photo != null && mounted) {
          await _capture(CaptureMedia.photo(photo));
        }
      case LaunchAction.type:
        await _type();
      case LaunchAction.statement || LaunchAction.image when bytes == null:
        showMessage(context, 'Não foi possível abrir o arquivo compartilhado.');
      case LaunchAction.statement:
        await _import((name: request.name, bytes: bytes!));
      case LaunchAction.image:
        // Print de extrato tem muitas linhas e precisa da conferência; cupom
        // entra direto. Só a pessoa sabe qual dos dois mandou.
        final isStatement = await showAppSheet<bool>(
          context,
          (context) => SheetFrame(
            title: 'O que é esta imagem?',
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_rounded),
                  title: const Text('Cupom ou comprovante'),
                  subtitle: const Text('Lança na hora'),
                  onTap: () => Navigator.pop(context, false),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.list_alt_rounded),
                  title: const Text('Extrato ou fatura'),
                  subtitle: const Text('Mostra a lista para conferir'),
                  onTap: () => Navigator.pop(context, true),
                ),
              ],
            ),
          ),
        );
        if (isStatement == null || !mounted) return;
        await (isStatement
            ? _import((name: request.name, bytes: bytes!))
            : _capture(CaptureMedia.photo(bytes!)));
    }
  }

  void _onStore() {
    if (_launchChecked || !_store.ready) return;
    _launchChecked = true;
    // Depois do quadro em que a tela principal aparece.
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeLaunch());
  }

  void _setMonth(DateTime month) {
    // Um mês a mais, porque Relatórios compara com o anterior.
    _store.ensureMonth(DateTime(month.year, month.month - 1));
    setState(() => _month = month);
  }

  Future<void> _capture(CaptureMedia? photo) async {
    // Tocar no widget com uma gravação aberta não pode abrir outra por cima.
    if (_capturing) return;
    _capturing = true;
    try {
      await showAppSheet<void>(
        context,
        (_) => CaptureSheet(store: _store, photo: photo),
      );
    } finally {
      _capturing = false;
    }
  }

  Future<void> _photo() async {
    final bytes = await pickReceiptPhoto(context);
    if (bytes != null && mounted) await _capture(CaptureMedia.photo(bytes));
  }

  Future<void> _import(StatementFile? file) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MoneyPrivacy(
        hidden: _hidden,
        child: ImportScreen(store: _store, file: file),
      ),
    ),
  );

  Future<void> _type() async {
    final result = await showAppSheet<EntryResult>(
      context,
      (_) => EntrySheet(store: _store),
    );
    if (result == EntryResult.saved && mounted) {
      showMessage(context, 'Lançado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        if (!_store.ready) return _loading(context);
        if (_memberId != null && _store.member(_memberId) == null) {
          _memberId = null;
        }
        return MoneyPrivacy(hidden: _hidden, child: _scaffold(context));
      },
    );
  }

  Widget _loading(BuildContext context) {
    final offline = _store.syncStatus == SyncStatus.offline;
    if (_store.error != null || offline) {
      return ErrorPage(
        title: offline
            ? 'O primeiro acesso precisa de internet'
            : 'Não foi possível abrir sua Casa',
        description: offline
            ? 'Depois de carregar uma vez, o app funciona sem conexão.'
            : 'Confira sua internet e tente de novo.',
        onRetry: _store.retry,
        onSignOut: AuthService.signOut,
      );
    }
    return Scaffold(
      body: Center(
        child: Semantics(
          label: 'Abrindo sua Casa',
          child: const CircularProgressIndicator(),
        ),
      ),
    );
  }

  Widget _scaffold(BuildContext context) {
    final body = switch (_tab) {
      0 => HomeTab(
        store: _store,
        month: _month,
        memberId: _memberId,
        onMonth: _setMonth,
        onMember: (id) => setState(() => _memberId = id),
        onSpeak: () => _capture(null),
        onPhoto: _photo,
        onType: _type,
        onOpenTransactions: () => _goTo(1),
        onInvite: () => inviteFlow(context, _store),
        onRedeem: () => redeemFlow(context, _store),
      ),
      1 => TransactionsTab(
        store: _store,
        month: _month,
        memberId: _memberId,
        onMonth: _setMonth,
        onMember: (id) => setState(() => _memberId = id),
      ),
      2 => ReportsTab(
        store: _store,
        month: _month,
        memberId: _memberId,
        onMonth: _setMonth,
        onMember: (id) => setState(() => _memberId = id),
      ),
      _ => HouseTab(store: _store),
    };
    return PopScope(
      // Voltar sai da aba antes de sair do app.
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(0);
      },
      child: Scaffold(
        // O conteúdo passa por baixo da barra de vidro.
        extendBody: true,
        appBar: AppBar(
          title: Text(switch (_tab) {
            0 => _store.household?.name ?? 'Finança',
            1 => 'Extrato',
            2 => 'Relatórios',
            _ => 'Casa',
          }),
          actions: [
            if (_tab == 1 && _store.canWrite)
              IconButton(
                onPressed: () => _import(null),
                tooltip: 'Importar do banco',
                icon: const Icon(Icons.upload_file_rounded),
              ),
            if (_store.syncStatus != SyncStatus.synced)
              _SyncHint(status: _store.syncStatus),
            IconButton(
              onPressed: () => setState(() => _hidden = !_hidden),
              tooltip: _hidden ? 'Mostrar valores' : 'Esconder valores',
              icon: Icon(
                _hidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SlideFadeSwitcher(
                index: _tab,
                forward: _forward,
                child: body,
              ),
            ),
          ),
        ),
        bottomNavigationBar: _BottomBar(
          selected: _tab,
          canAdd: _store.canWrite,
          onSelected: _goTo,
          onAdd: _type,
          onSpeak: () => _capture(null),
        ),
      ),
    );
  }
}

class _SyncHint extends StatelessWidget {
  const _SyncHint({required this.status});
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final offline = status == SyncStatus.offline;
    final text = offline
        ? 'Sem conexão. O que você lançar fica salvo aqui e é enviado depois.'
        : 'Enviando seus lançamentos.';
    return IconButton(
      onPressed: () => showMessage(context, text),
      tooltip: offline ? 'Sem conexão' : 'Enviando',
      icon: Icon(
        offline ? Icons.cloud_off_rounded : Icons.cloud_upload_outlined,
        color: offline ? context.colors.warning : context.colors.inkMuted,
      ),
    );
  }
}

/// Barra de vidro solta do rodapé. O marcador corre até a aba escolhida.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.selected,
    required this.canAdd,
    required this.onSelected,
    required this.onAdd,
    required this.onSpeak,
  });

  final int selected;
  final bool canAdd;
  final ValueChanged<int> onSelected;
  final VoidCallback onAdd;
  final VoidCallback onSpeak;

  static const _height = 64.0;
  static const _radius = BorderRadius.all(Radius.circular(24));
  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Início'),
    (Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Extrato'),
    (Icons.bar_chart_outlined, Icons.bar_chart_rounded, 'Relatórios'),
    (Icons.people_outline_rounded, Icons.people_rounded, 'Casa'),
  ];

  @override
  Widget build(BuildContext context) {
    final slots = canAdd ? 5 : 4;
    // O botão de lançar ocupa o meio e empurra as duas últimas abas.
    final slot = canAdd && selected > 1 ? selected + 1 : selected;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Glass(
              borderRadius: _radius,
              child: SizedBox(
                height: _height,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final width = box.maxWidth / slots;
                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: motion(context, 320),
                          curve: Curves.easeOutQuint,
                          left: width * slot + 4,
                          width: width - 8,
                          top: 5,
                          bottom: 5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: context.colors.brand.withValues(
                                alpha: 0.32,
                              ),
                              borderRadius: const BorderRadius.all(
                                Radius.circular(19),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            _item(context, 0),
                            _item(context, 1),
                            if (canAdd) Expanded(child: _add(context)),
                            _item(context, 2),
                            _item(context, 3),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _add(BuildContext context) => Center(
    child: Tooltip(
      message: 'Novo lançamento. Segure para falar',
      // O toque longo aqui é ação, não dica.
      triggerMode: TooltipTriggerMode.manual,
      child: Pressable(
        child: Material(
          color: context.colors.brand,
          borderRadius: AppRadii.medium,
          child: InkWell(
            borderRadius: AppRadii.medium,
            onTap: onAdd,
            onLongPress: onSpeak,
            child: SizedBox(
              width: 52,
              height: 48,
              child: Icon(
                Icons.add_rounded,
                size: 28,
                color: context.colors.ink,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _item(BuildContext context, int index) {
    final (icon, activeIcon, label) = _items[index];
    final active = selected == index;
    final color = active ? context.colors.ink : context.colors.inkMuted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        excludeSemantics: true,
        onTap: () => onSelected(index),
        child: InkWell(
          onTap: () => onSelected(index),
          borderRadius: _radius,
          child: SizedBox(
            height: _height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: motion(context, 180),
                  child: Icon(
                    active ? activeIcon : icon,
                    key: ValueKey(active),
                    color: color,
                    size: 24,
                  ),
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
