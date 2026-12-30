# Arquitetura e contrato entre agentes

Flutter + Riverpod (sem geração de código) + Firebase (Auth por e-mail/senha, Firestore). Português na interface, código em inglês.

## Regras que não se negociam
1. **Offline primeiro, sem perda.** A tela nunca espera (`await`) a confirmação do servidor: o Firestore grava localmente e sincroniza depois. Transações falham offline: usar `WriteBatch` e `FieldValue.increment`.
2. **Dois celulares ao mesmo tempo.** Quantidade da despensa só muda por incremento, junto com um registro em `movements`. Edições de lista alteram apenas os campos mexidos.
3. **Dinheiro em centavos inteiros** (`int`), nunca `double`.
4. **Fechar compra é idempotente:** id da compra gerado no aparelho antes de gravar; um único batch.
5. **Nada de preço inventado.** Preço vem do que a casa pagou ou de fonte identificada.
6. Cupom fiscal sempre passa por revisão antes de salvar.
7. **Um documento estranho nunca esconde os outros.** A leitura (`fromMap`) não lança erro: o que não dá para ler vira o valor padrão. Campo novo entra também no `hasOnly` de `firestore.rules`.
8. Ao trocar de conta, o app recomeça do zero (`AccountScope`); no navegador, sair apaga a cópia local.
9. Sem Firebase configurado, o app roda em modo local (só neste aparelho) e avisa isso na tela.

## Coleções
- `users/{uid}`: name, houseId
- `invites/{code}`: houseId, createdBy, expiresAt
- `houses/{houseId}`: name, city, memberIds[], members{uid: name}, joinCode (código usado na última entrada), inviteCode e inviteUntil (o convite aberto, um por vez, gasto por quem entra). O primeiro de `memberIds` cuida da casa: só essa pessoa remove outras. Quem sai ou é removido leva junto o convite aberto
- `houses/{houseId}/pantry/{id}`: PantryItem. `preferredBrand` é a marca que a casa prefere; `brand`, a que tem em casa (mais de uma separadas por vírgula). Marcar um item da lista sem trocar a marca conta como ter pego a preferida (`lib/core/brands.dart`)
- `houses/{houseId}/movements/{id}`: Movement
- `houses/{houseId}/list/{id}`: ListItem
- `houses/{houseId}/purchases/{id}`: Purchase (itens embutidos), com `byUid` conferido pelas regras. O nome mostrado vem de `members[byUid]`; `byName` só vale para quem já saiu
- `houses/{houseId}/replaced/{idDaCompraAntiga}`: marca de compra substituída por cupom (só criação)

## Camadas e donos
| Pasta | Dono |
|---|---|
| `lib/core/` (modelos e interface `HouseRepository`) | chefe |
| `lib/data/`, `firestore.rules`, `test/data/` | mid-end/integrador |
| `lib/theme/`, `lib/widgets/` | UI |
| `lib/features/auth, home, list, history/`, `lib/app.dart` | front-end |
| `lib/features/pantry/`, `lib/core/planner.dart` | despensa |
| `lib/features/receipt/` | cupom fiscal |
| `lib/features/prices/` | valores e imagens |
| `test/`, `integration_test/` | teste |
| `.github/workflows/`, `android/`, `ios/` | build |

## Componentes compartilhados (UI entrega, todos usam)
Material vem de `package:material_ui/material_ui.dart` nesta versão do Flutter. `lib/theme/app_theme.dart`: `AppTheme.light()`, `AppTheme.dark()`, extensão `AppColors` (`warning`, `onWarning`, `warningContainer`, `onWarningContainer`), via `Theme.of(context).extension<AppColors>()!`.

`lib/widgets/widgets.dart` exporta:
- `ProductAvatar({required String name, String? emoji, String? imageUrl, double size = 44})`
- `QtyStepper({required double value, required String unit, required ValueChanged<double> onChanged, double min = 0, double? step})`
- `Future<MoneyEntry?> showMoneyKeypad(BuildContext context, {required String title, int? initialCents})`; `MoneyEntry(int? cents)`; retorno null = fechou sem alterar; `cents` null = limpar preço
- `void showUndo(BuildContext context, String message, VoidCallback onUndo)`
- `EmptyState({required IconData icon, required String title, required String message, Widget? action})`
- `CategoryHeader({required String category, String? trailing})`
- `SyncBanner()` (lê os providers; mostra modo local, pendências e erros)
- `Future<T?> showAppSheet<T>(BuildContext context, {required String title, required WidgetBuilder builder})`

Telas de entrada: `ListScreen`, `HistoryScreen`, `HouseScreen`, `AuthGate` (front), `PantryScreen` e `Future<void> showPantrySuggestions(BuildContext context)` em `lib/features/pantry/pantry.dart` (despensa), `PricesView` em `lib/features/prices/prices_view.dart` (valores), `ReceiptFlowScreen` (cupom).
Comum: `lib/core/format.dart` (centavos, quantidade, `normalizeName`) e `lib/core/catalog.dart` (`catalogProvider`, `categories`).
