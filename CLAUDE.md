# Vamos às Compras

App Flutter de despensa e compras do mês, para uma casa com mais de um celular. Android e iPhone; Firebase opcional (sem ele, modo local). Textos do app e documentação em português; código e comentários em inglês.

## Antes de concluir uma mudança
- `flutter analyze` e `flutter test`, sem pular testes. Versão do Flutter: `.github/workflows/ci.yml`.
- Mudou `firestore.rules`: `cd tools/rules-test && npm install && npm test`, e avise que as regras precisam ser publicadas de novo no Firebase.
- Mudou `lib/data/firebase`: `tools/e2e/run.sh [pasta de trabalho]` (dois celulares simulados). Usa as mesmas portas dos testes de regras; rode um de cada vez.

## Regras do projeto
- `docs/00-arquitetura.md` é o contrato entre as partes; `docs/02-ux.md` guia as telas.
- A tela nunca espera a rede. Gravações da casa usam lote com `FieldValue.increment`, não transação: transação falha sem internet. Só criar casa, convidar e entrar exigem internet.
- Dinheiro em centavos inteiros. Compras e movimentos só se criam, nunca se alteram.
- Valores do Firebase entram por `--dart-define`; nunca vão para o repositório, que é público. O mesmo vale para chaves de assinatura e dados pessoais.
