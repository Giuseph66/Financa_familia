# Finança

Controle de dinheiro da casa, feito em Flutter. Funciona sem internet e
sincroniza entre os celulares da mesma Casa.

## Lançar um gasto

- **Falar:** "45 de gasolina ontem", "120 no mercado, é da casa".
- **Foto:** cupom, recibo ou comprovante de Pix.
- **Digitar:** valor, descrição e pronto.

- **Widget e atalhos (Android):** os três botões na tela inicial, e os mesmos ao
  segurar o ícone do app.

Áudio e foto são lidos pelo Gemini. O que tem valor claro entra sozinho e pode
ser desfeito ou corrigido na mesma tela. O que ficou em dúvida espera conferência.

## Importar do banco

Extrato da conta ou fatura do cartão, por Casa → Importar do banco, pela aba
Extrato ou compartilhando o arquivo com o Finança.

- OFX e CSV são lidos no celular. PDF e imagem vão para o Gemini.
- Nada entra sem conferência. O que já foi lançado aparece separado, e importar
  o mesmo arquivo de novo não duplica.
- Pagamento de fatura e dinheiro guardado viram transferência entre contas.
- Para sugerir categoria, só o nome de compras vai para a IA. Nomes de Pix não.

## Backend

Firebase, projeto `financa-casa-2027` (plano gratuito):

- **Authentication:** e-mail e senha.
- **Firestore:** tudo fica em `households/{casa}`. As permissões estão em
  [firestore.rules](firestore.rules).
- **Chaves de IA:** no documento `config/gemini`. Nunca no código nem no APK.

Publicar mudanças nas regras:

```sh
firebase deploy --only firestore --project financa-casa-2027
```

## Desenvolver

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

| Pasta | O que tem |
|---|---|
| `lib/data` | Modelos e `FinancaStore`, a única porta para o Firestore |
| `lib/features/capture` | Áudio e foto para lançamento |
| `lib/features/statement` | Leitura de extrato e fatura, e conferência |
| `lib/features/entry` | Folha de lançamento digitado |
| `lib/features/shell` | Abas e estado de navegação |
| `lib/design_system` | Tokens, tema e componentes, descritos em [DESIGN.md](DESIGN.md) |

`docs/` é a especificação original, da época do Supabase. `supabase/` guarda as
migrations antigas. Nenhum dos dois é usado pelo app atual.
