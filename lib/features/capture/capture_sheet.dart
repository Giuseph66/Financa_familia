import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/capture/capture_reader.dart';
import 'package:financa/features/entry/entry_sheet.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Falar ou fotografar, e o lançamento entra sozinho.
///
/// O que a IA entendeu com certeza é gravado na hora e pode ser desfeito
/// aqui mesmo. O que ficou sem valor ou em dúvida espera a pessoa completar.
/// Uma falha nunca joga fora o áudio ou a foto: dá para tentar de novo.
class CaptureSheet extends StatefulWidget {
  /// [photo] nulo significa gravar áudio.
  const CaptureSheet({required this.store, this.photo, super.key});

  final FinancaStore store;
  final CaptureMedia? photo;

  @override
  State<CaptureSheet> createState() => _CaptureSheetState();
}

enum _Stage { preparing, recording, reading, done, failed }

class _Entry {
  _Entry(this.item, this.savedId);
  final CapturedItem item;
  String? savedId;
  var discarded = false;
}

class _CaptureSheetState extends State<CaptureSheet> {
  static const _maxDuration = Duration(seconds: 60);

  late final CaptureReader _reader = CaptureReader(widget.store);
  AudioRecorder? _recorder;
  Timer? _ticker;
  final _clock = Stopwatch();
  double _level = 0;

  var _stage = _Stage.preparing;
  CaptureMedia? _media;
  String _failure = '';
  String _heard = '';
  List<_Entry> _entries = const [];

  @override
  void initState() {
    super.initState();
    final photo = widget.photo;
    if (photo == null) {
      unawaited(_startRecording());
    } else {
      _media = photo;
      unawaited(_read());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    final recorder = _recorder;
    if (recorder != null) unawaited(_discard(recorder));
    _reader.close();
    super.dispose();
  }

  static Future<void> _discard(AudioRecorder recorder) async {
    try {
      // Fechar no meio da gravação apaga o arquivo temporário junto.
      await recorder.cancel();
    } catch (_) {
      // Já estava parado.
    }
    try {
      await recorder.dispose();
    } catch (_) {
      // Nada a liberar.
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.failed;
      _failure = message;
    });
  }

  Future<void> _startRecording() async {
    setState(() {
      _stage = _Stage.preparing;
      _media = null;
    });
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        _fail(
          'O Finança precisa do microfone para ouvir você. Libere nos '
          'ajustes do celular.',
        );
        return;
      }
      final directory = await getTemporaryDirectory();
      if (!mounted) return;
      // Mono e 16 kHz bastam para voz e deixam o envio leve no 4G.
      await recorder.start(
        const RecordConfig(
          bitRate: 48000,
          sampleRate: 16000,
          numChannels: 1,
          noiseSuppress: true,
        ),
        path:
            '${directory.path}/fala-${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
    } catch (_) {
      _fail('Não foi possível usar o microfone agora.');
      return;
    }
    if (!mounted) return;
    _clock
      ..reset()
      ..start();
    setState(() => _stage = _Stage.recording);
    _ticker = Timer.periodic(const Duration(milliseconds: 150), (_) async {
      if (_clock.elapsed >= _maxDuration) {
        unawaited(_stopRecording());
        return;
      }
      double level = 0;
      try {
        final amplitude = await recorder.getAmplitude();
        // De -45 dB (silêncio) a 0 dB (voz alta) para 0..1.
        level = ((amplitude.current + 45) / 45).clamp(0.0, 1.0);
      } catch (_) {
        // O medidor é só retorno visual.
      }
      if (mounted && _stage == _Stage.recording) {
        setState(() => _level = level);
      }
    });
  }

  Future<void> _stopRecording() async {
    if (_stage != _Stage.recording) return;
    _ticker?.cancel();
    _clock.stop();
    setState(() => _stage = _Stage.reading);
    try {
      final path = await _recorder?.stop();
      if (path == null) throw const FileSystemException();
      final file = File(path);
      final bytes = await file.readAsBytes();
      unawaited(file.delete().then((_) {}, onError: (_) {}));
      if (_clock.elapsedMilliseconds < 700) {
        _fail(
          'Ficou curto demais. Toque em gravar e fale o valor e o que foi.',
        );
        return;
      }
      _media = CaptureMedia.audio(bytes);
    } catch (_) {
      _fail('A gravação não foi salva. Grave de novo.');
      return;
    }
    await _read();
  }

  Future<void> _read() async {
    final media = _media;
    if (media == null || !mounted) return;
    setState(() => _stage = _Stage.reading);
    final CaptureResult result;
    try {
      result = await _reader.read(media);
    } on FinancaException catch (error) {
      _fail(error.message);
      return;
    } catch (_) {
      _fail('Não foi possível ler agora.');
      return;
    }
    // Fechou a folha enquanto lia: não grava nada pelas costas da pessoa.
    if (!mounted) return;
    if (result.items.isEmpty) {
      _fail(
        media.isPhoto
            ? 'Não achei um valor pago nesta foto.'
            : 'Não ouvi nenhum gasto ou recebimento.',
      );
      return;
    }
    final entries = <_Entry>[];
    for (final (index, item) in result.items.indexed) {
      String? id;
      if (item.canSave) {
        try {
          id = widget.store.createTransaction(_draftFor(item, index));
        } on FinancaException {
          // Fica pendente, e a folha de lançamento mostra o motivo.
        }
      }
      entries.add(_Entry(item, id));
    }
    setState(() {
      _heard = result.heard;
      _entries = entries;
      _stage = _Stage.done;
    });
  }

  /// A foto vira comprovante só do primeiro item, para não gravar cópias.
  TransactionDraft _draftFor(CapturedItem item, int index) {
    final media = _media;
    final attach =
        media != null &&
        media.isPhoto &&
        index == 0 &&
        media.bytes.length < FinancaStore.maxReceiptBytes;
    return item.toDraft().copyWith(receiptBytes: attach ? media.bytes : null);
  }

  void _undo(_Entry entry) {
    final saved = _saved(entry);
    if (saved == null) return;
    widget.store.deleteTransaction(saved);
    setState(() {
      entry
        ..savedId = null
        ..discarded = true;
    });
  }

  FinanceTransaction? _saved(_Entry entry) {
    for (final item in widget.store.transactions) {
      if (item.id == entry.savedId) return item;
    }
    return null;
  }

  Future<void> _open(_Entry entry, int index) async {
    final saved = _saved(entry);
    // Gravado, mas ainda não voltou do banco: abrir agora criaria outro.
    if (saved == null && entry.savedId != null) return;
    final result = await showAppSheet<EntryResult>(
      context,
      (_) => EntrySheet(
        store: widget.store,
        editing: saved,
        prefill: saved == null ? _draftFor(entry.item, index) : null,
        onRemove: saved == null ? null : () => _undo(entry),
      ),
    );
    if (!mounted || result == null) return;
    if (saved == null && result == EntryResult.saved) {
      // Completado à mão: some da lista de pendências.
      setState(() => _entries = [..._entries]..remove(entry));
      if (_entries.isEmpty) Navigator.pop(context);
    }
  }

  Future<void> _typeInstead() async {
    final media = _media;
    final photo = media != null && media.isPhoto ? media.bytes : null;
    final navigator = Navigator.of(context);
    final store = widget.store;
    final account = store.accounts.firstOrNull;
    navigator.pop();
    final result = await showAppSheet<EntryResult>(
      navigator.context,
      (_) => EntrySheet(
        store: store,
        prefill: photo == null || account == null
            ? null
            : TransactionDraft(
                kind: 'expense',
                amountCents: 0,
                accountId: account.id,
                occurredAt: DateTime.now(),
                memberId: store.uid,
                receiptBytes: photo,
              ),
      ),
    );
    if (result == EntryResult.saved && navigator.mounted) {
      showMessage(navigator.context, 'Lançado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, body, footer) = switch (_stage) {
      _Stage.preparing || _Stage.recording => (
        'Fale o que foi',
        _recordingBody(context),
        FilledButton.icon(
          onPressed: _stage == _Stage.recording ? _stopRecording : null,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Pronto, lançar'),
        ),
      ),
      _Stage.reading => ('Entendendo', _readingBody(context), null),
      _Stage.done => (
        _entries.any((entry) => entry.savedId != null)
            ? 'Lançado'
            : 'Falta completar',
        _doneBody(context),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ),
      _Stage.failed => ('Não deu certo', _failedBody(context), null),
    };
    return SheetFrame(title: title, footer: footer, child: body);
  }

  Widget _recordingBody(BuildContext context) {
    final seconds = _clock.elapsed.inSeconds;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final size = reduceMotion ? 88.0 : 88 + 36 * sqrt(_level);
    return Column(
      children: [
        Text(
          'Diga o valor e o que foi. Ex.: "45 de gasolina ontem" ou '
          '"120 no mercado, é da casa".',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: context.colors.inkMuted),
        ),
        SizedBox(
          height: 152,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.colors.brand,
              ),
              child: Icon(
                Icons.mic_rounded,
                size: 36,
                color: context.colors.ink,
              ),
            ),
          ),
        ),
        Semantics(
          liveRegion: _stage == _Stage.recording && seconds == 0,
          child: Text(
            _stage == _Stage.preparing
                ? 'Abrindo o microfone…'
                : 'Gravando  0:${seconds.toString().padLeft(2, '0')}',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'O áudio é enviado ao Gemini, do Google, para virar lançamento.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }

  Widget _readingBody(BuildContext context) {
    final media = _media;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Column(
        children: [
          if (media != null && media.isPhoto) ...[
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              child: Image.memory(
                media.bytes,
                height: 180,
                cacheHeight: 540,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            liveRegion: true,
            child: Text(
              media != null && media.isPhoto
                  ? 'O Gemini está lendo a foto…'
                  : 'Ouvindo o que você disse…',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _failedBody(BuildContext context) {
    final media = _media;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(_failure, style: Theme.of(context).textTheme.bodyLarge),
        ),
        const SizedBox(height: AppSpacing.xl),
        if (media != null) ...[
          FilledButton(onPressed: _read, child: const Text('Tentar de novo')),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (widget.photo == null) ...[
          OutlinedButton(
            onPressed: _startRecording,
            child: const Text('Gravar de novo'),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        TextButton(onPressed: _typeInstead, child: const Text('Digitar')),
      ],
    );
  }

  Widget _doneBody(BuildContext context) {
    // O store avisa quando um item é editado na folha por cima desta.
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_heard.isNotEmpty) ...[
            Text(
              _media?.isPhoto ?? false ? _heard : '"$_heard"',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final (index, entry) in _entries.indexed)
            _row(context, entry, index),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, _Entry entry, int index) {
    final store = widget.store;
    final item = entry.item;
    final saved = _saved(entry);
    final category = store.category(saved?.categoryId ?? item.categoryId);
    final kind = saved?.kind ?? item.kind;
    final cents = saved?.amountCents ?? item.amountCents;
    final shared = saved?.isShared ?? item.splitMemberIds.isNotEmpty;
    final member = store.member(saved?.memberId ?? item.memberId);
    final owner = shared
        ? 'Da casa'
        : member == null
        ? null
        : shortName(member, store.members);
    final details = [
      dayLabel(saved?.occurredAt ?? item.occurredAt),
      if (store.members.length > 1) ?owner,
      if (store.accounts.length > 1)
        ?store.account(saved?.accountId ?? item.accountId)?.name,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                icon: categoryIcon(category),
                color: categoryColor(context, category),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      saved?.description ??
                          item.description ??
                          category?.name ??
                          'Sem descrição',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '${category?.name ?? 'Sem categoria'} · $details',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (cents == null)
                Text(
                  'Sem valor',
                  style: TextStyle(color: context.colors.warning),
                )
              else
                MoneyText(
                  kind == 'income' ? cents : -cents,
                  showPlus: true,
                  color: kind == 'income' ? context.colors.income : null,
                ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (entry.discarded)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'Desfeito',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                )
              else if (entry.savedId != null) ...[
                TextButton(
                  onPressed: () => _undo(entry),
                  child: const Text('Desfazer'),
                ),
                TextButton(
                  onPressed: () => _open(entry, index),
                  child: const Text('Corrigir'),
                ),
              ] else
                TextButton(
                  onPressed: () => _open(entry, index),
                  child: Text(
                    cents == null ? 'Informar valor' : 'Conferir e lançar',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
