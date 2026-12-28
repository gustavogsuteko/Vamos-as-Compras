# Vamos às Compras

Despensa e lista de compras compartilhadas da casa, para Android e iPhone (Flutter + Firebase).

- **Despensa:** retirada em um toque, com registro de quem retirou, e previsão do que vai acabar.
- **Lista:** montada a partir da despensa e completada por texto livre (`2 leite, café 500g`).
- **No mercado:** marcar, informar o preço e ver o total, mesmo sem internet.
- **Cupom fiscal:** foto da nota, revisão e conferência com o que foi marcado.
- **Histórico:** consumo e preços pagos por mercado.

Sem Firebase configurado o app roda em modo local, só no próprio aparelho.

## Documentação
| | |
|---|---|
| [Arquitetura](docs/00-arquitetura.md) | camadas, contratos e regras |
| [Pesquisa](docs/01-pesquisa.md) · [UX](docs/02-ux.md) · [Preços e imagens](docs/03-precos-e-imagens.md) | estudos |
| [Firebase](docs/04-firebase.md) | como criar o projeto gratuito |
| [Instalação](docs/05-instalacao.md) | Android e iPhone |

## Desenvolvimento
Flutter 3.50.4.

```sh
flutter pub get
flutter analyze && flutter test
flutter run                      # modo local
tools/e2e/run.sh                 # sincronização entre dois aparelhos, no emulador
(cd tools/rules-test && npm install && npm test)   # regras do Firestore
```
