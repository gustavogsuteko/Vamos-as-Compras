# 01 – Pesquisa: apps similares, fluidez e leitura de cupom

Data: 26/12/2026. Contexto: Flutter (Android + iOS), Firebase, casal em Curitiba, despensa e lista compartilhadas.

## Como ler este documento

- **[L]** página lida diretamente.
- **[B]** visto em **trecho ou resumo de busca**; a página original não foi aberta. É a maioria dos casos: a rede da sessão recusou `firebase.google.com` e `docs.flutter.dev`, e as demais fontes foram consultadas só pela busca.
- **[I]** inferência ou recomendação minha, sem fonte que a comprove.
- As reclamações são **indicativas**: vêm de agregadores e avaliações isoladas. Nenhuma tem contagem estatística.
- Preços de assinatura mudam e variam por país; servem só de referência.

## 1. Tabela comparativa

| App | Qualidades | Limitações e reclamações | O que levar para o nosso app [I] |
|---|---|---|---|
| **Bring!** | Lista compartilhada, visual minimalista; ~4,7 na App Store [B][1] | Excesso de anúncios, inclusive na própria lista; seções não ocultáveis; não reordena itens; item some quando a 2ª pessoa adiciona o mesmo [B][1] | Sem anúncios; tratar item duplicado de forma explícita |
| **AnyList** | Sincronização elogiada entre aparelhos; compartilhar é grátis [B][2][3] | Interface "que precisa de manual"; widget só atualiza ao abrir o app; plano família considerado caro [B][3] | Simplicidade antes de recursos |
| **Listonic** | Compartilha sem exigir conta da outra pessoa; 4,7 no Google Play (~305 mil avaliações) [B][2][4] | Anúncios intrusivos e itens patrocinados na lista; premium não reconhecido; listas que somem [B][4] | Só o usuário coloca itens na lista |
| **OurGroceries** | Atualização em tempo real elogiada; simples [B][5] | Compartilha pelo mesmo e-mail em todos os aparelhos; anúncio no plano grátis; falhas com a Siri [B][5] | Contas separadas + casa compartilhada, para saber **quem** fez o quê |
| **Out of Milk** | Fácil; junta lista e despensa [B][6] | Suporte admite falha de sincronização para alguns; lista de 30 itens apagada; itens novos somem; piora após atualizações [B][6] | Nunca apagar sem desfazer; mostrar estado de sincronização |
| **Pantry Check** | Bom leitor de código de barras; grátis até 200 itens [B][7] | Botões pequenos ("not fat finger friendly"); digitação manual pesada (fonte fraca) [B][7] | Alvos de toque grandes; pouca digitação |
| **KitchenPal** | Biblioteca declarada de 4 mi+ de produtos; scanner elogiado; compartilha a cozinha [B][8] | Perda de dados e falha no compartilhamento familiar; scan foi para plano pago; validade que some após uso [B][8] | Histórico de movimentos que permita recuperar o saldo |
| **Grocy** | Estoque completo, código de barras, API, módulos que podem ser desligados [B][9] | Exige servidor próprio; "not user friendly"; fluxos complicados [B][9] | Poucos campos obrigatórios; avançado escondido |
| **SoftList** (BR) | 4,6 com ~55 mil avaliações; histórico, gráficos, compara preço entre lojas [B][10] | Nuvem exige conta; reclamações não encontradas | Histórico de preço por loja tem demanda no Brasil |
| **Meu Carrinho** (BR) | Catálogo extenso, controle de gasto [B][11] | Poucos mercados para comparar; há mais de um app com esse nome [B][11] | Não prometer comparação sem dados locais |
| **Menor Preço / Nota Paraná** | Gratuito, oficial, baseado em NFC-e; busca por nome ou código de barras; desde dez/2024 indica a loja com menor total para a lista [B][12] | Mostra o valor da **última nota**, não necessariamente o da prateleira; salvar lista exige cadastro; ~3,9 no Google Play, com relatos de erro [B][12] | Melhor referência local; sempre exibir data e loja do preço |

**Lacunas:** não encontrei uma API pública do Menor Preço, nem reclamações verificáveis de SoftList e Meu Carrinho, nem o limite grátis do KitchenPal. Não confirmei o funcionamento offline de OurGroceries e Grocy. Não encontrei confirmação de que Bring!, AnyList ou OurGroceries registrem preço por item.

## 2. Reclamações recorrentes

1. **Itens ou listas que somem, sincronização falha:** Bring!, Listonic, Out of Milk, KitchenPal [B]. É a que mais quebra a confiança [I].
2. **Anúncios e itens patrocinados na lista:** Bring!, Listonic [B].
3. **Recurso básico que vira pago ou assinatura não reconhecida:** KitchenPal, Listonic [B].
4. **Interface complicada ou difícil de tocar:** AnyList, Grocy, Pantry Check [B].
5. **Trabalho de manter a despensa em dia:** procurei relatos de abandono por esse motivo e **não encontrei evidência direta**. Continua sendo o principal risco do produto [I].

## 3. Lições acionáveis priorizadas [I, apoiadas nas seções 1, 2 e 4]

**P0 – sem isto o app não serve**
1. **Nunca perder dado:** exclusão lógica, "Desfazer" e registro de quem alterou e quando.
2. **Offline primeiro:** toque reflete na hora; a rede confirma depois. O sinal dentro do mercado pode falhar.
3. **Duas contas, uma casa:** convite por código ou link; nada de senha compartilhada.
4. **Adicionar item em até 2 toques:** campo sempre visível, sugestões do histórico local, Enter adiciona e mantém o teclado aberto.
5. **Item repetido:** avisar "já está na lista (Ana)" e oferecer somar, sem mesclar nem apagar em silêncio.
6. **Cupom sempre com tela de revisão** antes de gravar na despensa ou no histórico.

**P1 – diferencial**

7. **Fechar o ciclo:** compra conferida → entrada na despensa → retirada → abaixo do mínimo → sugestão na lista.
8. **Retirada em 1 toque** (−1), com ajuste de quantidade opcional.
9. **Preço opcional ao marcar:** o check não espera o preço; o cupom preenche depois.
10. **Preço sempre com loja e data**, a partir das próprias compras do casal.
11. **Apelidos de produto:** associar "LTE INTEG XX 1L" a "Leite integral" uma vez e lembrar por loja (CNPJ).

**P2 – depois:** validade, widget, voz, gráficos avançados, consulta de ofertas externas.

## 4. Armadilhas técnicas e recomendações

### 4.1 Firestore: offline e escrita otimista

| Fato | Recomendação [I] |
|---|---|
| Persistência offline ligada por padrão em Android e Apple, cache padrão de 100 MB [B][13] | Manter ligada; não criar um segundo banco local só para isso |
| A escrita vai primeiro ao cache local e os listeners disparam antes do servidor [B][14] | A tela lê de `snapshots()`; evitar estado otimista paralelo |
| O Future de escrita só completa com a confirmação do servidor e fica pendente offline [B][13] (documentado no SDK JS; conferir no FlutterFire) | **Não dar `await` na escrita para liberar a tela**; tratar erro com `catchError`/`unawaited` |
| `hasPendingWrites` indica alteração ainda não enviada [B][14] | Ícone discreto "aguardando envio"; não bloquear o uso |
| Consultas offline varrem a coleção no cache por padrão [B][13] | Consultas pequenas, por lista ativa; histórico paginado |

### 4.2 Dois usuários ao mesmo tempo

- **Transações falham offline**; escritas em lote funcionam offline [B][15]. Usar lote no mercado e na despensa. Deixar transação para ações online, como aceitar convite.
- **`FieldValue.increment` evita ler-e-gravar** [B][15], mas **não é idempotente**. Há relato no FlutterFire de saldo divergente com rede instável [B][16]. O rastreador do SDK iOS, aberto em ago/2026, descreve a causa: se a conexão cai depois do commit e antes da confirmação, o lote é reenviado e o incremento **aplica duas vezes** [B][17]. Não encontrei correção publicada; conferir as notas da versão usada.
- **Recomendação [I]:** a verdade é a coleção `movimentos` (entrada, retirada, ajuste), só de inclusão, com ID gerado no aparelho. O saldo é um cache atualizado por `increment` **no mesmo lote**, recalculável pela soma dos movimentos.
- **Proteção contra reenvio:** permitir apenas `create` em `movimentos` nas regras. Assim um lote repetido tende a ser recusado por inteiro. A ideia aparece como contorno da comunidade [B][18], **não oficial**: testar no emulador e com queda real de rede.
- **Um documento por item**, nunca um array com a lista toda, e `update` só dos campos alterados. Assim um marca "comprado" e o outro muda a quantidade sem sobrescrita [I].
- No mesmo campo, assumir que prevalece a última escrita que chega ao servidor. Não obtive confirmação na documentação; gravar `atualizadoPor` e `atualizadoEm` [I].
- Dinheiro em **centavos inteiros**; peso e volume em g/ml inteiros. Evita erro de ponto flutuante [I].

### 4.3 Listas longas em Flutter

- `ListView.builder` constrói só os filhos visíveis; `itemExtent` ou `prototypeItem` poupa trabalho de rolagem [B][19].
- `saveLayer` é dos métodos mais caros; evitar `Opacity`, sobretudo em animação, e preferir cor semitransparente [B][19].
- Recomendações [I]: `ValueKey(item.id)`; widgets `const`; reconstruir só a linha alterada (`select`/provider por item); um listener por tela, fora do `build`; imagens em miniatura com cache; busca local com debounce curto; medir em modo **profile** nos dois aparelhos. A 120 Hz o orçamento é ~8 ms por quadro (cálculo: 1000/120).
- Reordenar itens comprados só após breve atraso, para a linha não fugir do dedo [I].

### 4.4 Cupom fiscal: QR Code ou OCR

| | QR Code da NFC-e (PR) | OCR da foto |
|---|---|---|
| **Como funciona** | O QR leva a uma URL com chave de acesso e parâmetros, **não a lista de itens** [B][20]. Os itens dependem de consultar a página da SEFA-PR | Texto extraído no aparelho; o app interpreta as linhas |
| **Qualidade** | Dados estruturados se a página abrir. Um serviço comercial declara retornar código, nome, quantidade, unidade, valor unitário e total no PR [B][21] | Sujeito a trocas como B/8, palavra na linha errada, papel térmico apagado, foto torta [B][22] |
| **Limites** | Precisa de internet; HTML pode mudar; fontes **divergem sobre captcha** no PR [B][23]; EAN não aparece entre os campos do serviço [B][21] | Sem taxa de acerto publicada para cupom de mercado no ML Kit; precisa de teste próprio |
| **Contingência** | Nota offline pode ser transmitida em até 24 h no PR [B][24]; a consulta logo após a compra pode falhar [I] | Funciona na hora |

- **Viabilidade no PR:** existe biblioteca .NET que declara suporte a NFC-e do PR extraindo o HTML da página do QR [L][25]. Não a executei e não sei se ainda funciona. A página da SEFA-PR **não foi testada** nesta pesquisa.
- **Padrão da comunidade:** se houver captcha, o próprio usuário o resolve e o app lê a página em seguida [B][26].
- **Ordem recomendada [I]:**
  1. Ler o QR Code e guardar a chave de 44 dígitos, que também **impede importar o mesmo cupom duas vezes**.
  2. Abrir a consulta oficial em WebView, iniciada pelo usuário, e extrair os itens. **Não burlar captcha**; avaliar os termos do portal antes de publicar.
  3. Se falhar, usar OCR no aparelho; se falhar, digitação rápida. Guardar a chave para tentar depois.
  4. Conferir `soma dos itens − descontos = total` e destacar as linhas divergentes.
  5. Revisão humana obrigatória; associar cada linha à lista e à despensa.
- **Parser isolado e versionado**, com testes sobre cupons reais anonimizados. Não gravar CPF; não registrar a URL completa em logs [I].
- **Versões:** o QR v3 está previsto na NT 2025.001, com a v2 ainda aceita, segundo a Receita do RS [B][27]. Aceitar ambas e extrair a chave sem depender do número de campos [I].
- **Pacotes:** `google_mlkit_text_recognition` e `mobile_scanner` cobrem as duas plataformas. As fontes divergem nas versões mínimas; planejar **minSdk 23 e iOS 15.5** e confirmar no pub.dev [B][28].

### 4.5 Comparação de preços

- Começar pelo **histórico do próprio casal**, que é confiável e não depende de terceiros [I].
- Menor Preço: oferecer atalho para o app ou site oficial. Não usar endpoint não documentado como dependência central [I].
- Comparar por **preço unitário** (R$/kg, R$/L), com data visível; preço antigo deve parecer antigo [I].

## 5. Validar antes de construir

1. Ler 5 a 10 cupons reais de mercados de Curitiba: QR abre? há captcha? os itens vêm completos?
2. Rodar OCR nos mesmos cupons e medir acerto por linha.
3. Retiradas simultâneas nos dois celulares, em modo avião e com rede instável; comparar saldo com a soma dos movimentos.
4. Confirmar na documentação oficial os itens [B] das seções 4.1 a 4.3.

## 6. Fontes

1. Bring!: [App Store CH](https://apps.apple.com/ch/app/580669177?see-all=reviews&platform=iphone), [iphone-ticker](https://www.iphone-ticker.de/einkaufsliste-bring-jetzt-mit-premium-abo-155218/)
2. Comparativos: [Listonic](https://listonic.com/best-grocery-list-apps) (parte interessada), [Macaron](https://macaron.im/blog/best-grocery-list-apps-shared-shopping)
3. AnyList: [Trustpilot](https://www.trustpilot.com/review/anylist.com), [avaliações](https://appshunter.io/ios/app/522167641/reviews), [App Store](https://apps.apple.com/app/522167641)
4. Listonic: [Trustpilot](https://ie.trustpilot.com/review/listonic.com), [chrome-stats](https://chrome-stats.com/d/id331302745), [JustUseApp](https://justuseapp.com/en/app/331302745/listonic-grocery-shopping-list/reviews)
5. OurGroceries: [avaliações](https://appshunter.io/ios/app/325851015/reviews), [App Store](https://apps.apple.com/us/app/id325851015), [The Gadgeteer, 2016](https://the-gadgeteer.com/?p=198599)
6. Out of Milk: [suporte](https://support.outofmilk.com/hc/en-us/articles/360025021912), [chrome-stats](https://chrome-stats.com/d/id564974992), [JustUseApp](https://justuseapp.com/en/app/564974992/grocery-list-out-of-milk/reviews)
7. Pantry Check: [App Store](https://apps.apple.com/us/app/id966702368), [marlvel.ai](https://marlvel.ai/api/llm/apps/food-drink/pantry-check) (fonte fraca)
8. KitchenPal: [Google Play](https://play.google.com/store/apps/details?id=fr.icuisto.icuisto&hl=en_GB&gl=US), [chrome-stats](https://chrome-stats.com/d/fr.icuisto.icuisto), [Product Hunt](https://producthunt.com/r/4aac5297b264ab), [Fango](https://fango.fi/en/blog/kitchenpal-app-alternatives/) (concorrente)
9. Grocy: [wiki](https://github.com/grocy/grocy/wiki), [AlternativeTo](https://alternativeto.net/software/grocy/about)
10. SoftList: [Google Play](https://play.google.com/store/apps/details?id=br.com.ridsoftware.shoppinglist&hl=en_US), [Tecnoblog](https://tecnoblog.net/responde/vai-ao-mercado-5-apps-para-montar-a-lista-de-compras/)
11. Meu Carrinho: [TechTudo](https://www.techtudo.com.br/tudo-sobre/meucarrinho-lista-de-compras/), [Google Play](https://play.google.com/store/apps/details?id=com.alisonbsilva.calcularCompras&hl=en_US)
12. Menor Preço: [Nota Paraná](https://www.notaparana.pr.gov.br/Pagina/Aplicativo-Menor-Preco), [listas](https://www.fazenda.pr.gov.br/Noticia/Aplicativo-Menor-Preco-ganha-funcoes-que-facilitam-pesquisa-de-produtos-em-listas-de), [Google Play](https://play.google.com/store/apps/details?id=br.gov.pr.celepar.sefa.mp&hl=en_US)
13. Firestore: [offline](https://firebase.google.com/docs/firestore/manage-data/enable-offline), [referência JS](https://firebase.google.com/docs/reference/js/firestore)
14. Firestore: [tempo real](https://firebase.google.com/docs/firestore/query-data/listen)
15. Firestore: [transações e lotes](https://firebase.google.com/docs/firestore/manage-data/transactions), [increment](https://firebase.blog/posts/2019/03/increment-server-side-cloud-firestore)
16. [flutterfire #12952](https://github.com/firebase/flutterfire/issues/12952)
17. [firebase-ios-sdk #16475](https://github.com/firebase/firebase-ios-sdk/issues/16475), [firebase-android-sdk #8440](https://github.com/firebase/firebase-android-sdk/issues/8440)
18. [react-native-firebase, discussão 5914](https://github.com/invertase/react-native-firebase/discussions/5914)
19. Flutter: [boas práticas](https://docs.flutter.dev/perf/best-practices), [ListView](https://api.flutter.dev/flutter/widgets/ListView-class.html)
20. QR v2: [Oobj](https://oobj.com.br/bc/qrcode-nfce-40), [manual do DANFE NFC-e](https://www.sefaz.rr.gov.br/Manual_do_DANFE_NFC-e_QR_Code.pdf)
21. [Infosimples – SEFAZ/PR NFC-e](https://infosimples.com/consultas/sefaz-pr-nfce/)
22. OCR: [guia de recibos](https://invoicedataextraction.com/blog/receipt-ocr-guide) (fornecedor), [patente US 10679087](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/10679087), [ML Kit](https://developers.google.com/ml-kit/vision/text-recognition)
23. Consulta: [Governo do PR](https://www.parana.pr.gov.br/servicos/Economia-e-Financas/Documentos-fiscais-eletronicos/Consultar-NFC-e-nota-fiscal-do-consumidor-eletronica-gzNEE1NO), [SAC SEFA](https://atendimento.fazenda.pr.gov.br/sacsefa/portal/assuntosReferente/22), [Contmatic](https://simplifique.contmatic.com.br/blogs/consulta-nfc-e-2026)
24. [NPF 100/2014 consolidada – SEFA-PR](https://sped.fazenda.pr.gov.br/sites/sped/arquivos_restritos/files/migrados/File/NFCE/NPF_100_2014_NFCe_Consolidada_com_NPF036_2015.pdf)
25. [dot-net-qr-leitura-doc-fiscal](https://github.com/alexandresanlim/dot-net-qr-leitura-doc-fiscal) (README lido)
26. Projetos encontrados na busca: [monitor-gastos-nfce](https://github.com/PATRICKstb/monitor-gastos-nfce), [leitor-fiscal](https://github.com/grupotmh/leitor-fiscal), [finscan](https://github.com/AlexandreNP9/finscan) (o resumo da busca não identificou qual deles usa o captcha manual)
27. [Receita RS – NT 2025.001](https://atendimento.receita.rs.gov.br/01-09-2025-regras-de-validacao-da-nt-2025-001), [NT v1.02](https://inventti.com.br/wp-content/uploads/2025/09/NT2025.001_v1.02-NFCe_qrCode_v3.pdf)
28. [google_mlkit_text_recognition](https://pub.dev/packages/google_mlkit_text_recognition), [mobile_scanner](https://pub.dev/packages/mobile_scanner/changelog)
